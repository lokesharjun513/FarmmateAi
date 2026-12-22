import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../../core/location/geocoding_client.dart';
import '../../../../core/location/location_service.dart' as core_location;
import '../../../../core/location/locations_client.dart';
import '../../../../shared/widgets/selection/farmmate_select.dart';

/// ============================================================
/// FARM LOCATION PICKER
/// ============================================================
///
/// Full-screen interactive map for choosing a farm's coordinates.
///
/// - OpenStreetMap tiles + optional Esri satellite layer
/// - Nominatim geocoding (search + reverse); Indian admin mapping
/// - movable center pin, zoom controls, GPS button
/// - two-way sync between the map and the address/PIN fields:
///   * PIN → village selection forward-geocodes the village's full
///     administrative address, animates the camera there and keeps
///     the official LGD names in the address fields;
///   * map move / GPS / search selection reverse-geocodes, then
///     aligns the result against the LGD index to populate the
///     correct PIN (with a dialog when a village has several PINs).
/// - single synchronized [_LocationSelection] state; every async
///   resolution carries a monotonic op id so stale responses can
///   never overwrite a newer selection
/// - never invents missing village/mandal/district/state/PIN values
///
/// Returns a [core_location.FarmLocationData] via [Navigator.pop]
/// when the user confirms. `null` means the user cancelled.
class FarmLocationPicker extends StatefulWidget {
  const FarmLocationPicker({
    super.key,
    this.initialLocation,
    this.gpsProvider,
    this.locationsClient,
    this.geocoder,
    this.locationService,
  });

  final core_location.FarmLocationData? initialLocation;

  /// Injectable GPS source (defaults to device [core_location.LocationService]).
  final Future<core_location.FarmLocationData?> Function()? gpsProvider;

  /// Injectable backend locations client (defaults to [LocationsClient]).
  final LocationsClient? locationsClient;

  /// Injectable geocoder (defaults to [NominatimClient]).
  final NominatimClient? geocoder;

  /// Injectable device-location service (access checks / settings).
  final core_location.LocationService? locationService;

  /// Pushes the picker full-screen; resolves to the picked location
  /// or `null` if cancelled.
  static Future<core_location.FarmLocationData?> open(
    BuildContext context, {
    core_location.FarmLocationData? initialLocation,
    Future<core_location.FarmLocationData?> Function()? gpsProvider,
    LocationsClient? locationsClient,
    NominatimClient? geocoder,
    core_location.LocationService? locationService,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<core_location.FarmLocationData>(
        fullscreenDialog: true,
        builder: (_) => FarmLocationPicker(
          initialLocation: initialLocation,
          gpsProvider: gpsProvider,
          locationsClient: locationsClient,
          geocoder: geocoder,
          locationService: locationService,
        ),
      ),
    );
  }

  @override
  State<FarmLocationPicker> createState() => _FarmLocationPickerState();
}

/// What produced the current location selection.
enum _LocationSource { initial, gps, search, villagePin, mapMove }

/// Where address resolution currently stands.
///
/// `idle` → nothing picked yet; `locatingVillage` → forward
/// geocoding a selected village; `resolvingAddress` → reverse
/// geocoding the map center; `error` → last resolution failed;
/// `conflict` → coordinates are unverified against a selected
/// village; `resolved` → coordinates and address are in sync.
enum _ResolutionStatus {
  idle,
  locatingVillage,
  resolvingAddress,
  error,
  conflict,
  resolved,
}

/// Single synchronized location-selection state. Every mutation of
/// the picker goes through [_FitSelection.copyWith] so the map, the
/// address fields and the PIN can never drift apart.
@immutable
class _LocationSelection {
  final double latitude;
  final double longitude;

  final String? pinCode;
  final String? state;
  final String? district;
  final String? mandal;
  final String? village;

  final _LocationSource source;
  final _ResolutionStatus status;

  const _LocationSelection({
    required this.latitude,
    required this.longitude,
    this.pinCode,
    this.state,
    this.district,
    this.mandal,
    this.village,
    required this.source,
    required this.status,
  });

  _LocationSelection copyWith({
    double? latitude,
    double? longitude,
    String? pinCode,
    String? state,
    String? district,
    String? mandal,
    String? village,
    _LocationSource? source,
    _ResolutionStatus? status,
    bool clearPinCode = false,
    bool clearState = false,
    bool clearDistrict = false,
    bool clearMandal = false,
    bool clearVillage = false,
  }) {
    return _LocationSelection(
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      pinCode: clearPinCode ? null : (pinCode ?? this.pinCode),
      state: clearState ? null : (state ?? this.state),
      district: clearDistrict ? null : (district ?? this.district),
      mandal: clearMandal ? null : (mandal ?? this.mandal),
      village: clearVillage ? null : (village ?? this.village),
      source: source ?? this.source,
      status: status ?? this.status,
    );
  }
}

class _FarmLocationPickerState extends State<FarmLocationPicker> {
  static const LatLng _indiaCenter = LatLng(20.5937, 78.9629);

  /// Delay before a user map move triggers reverse geocoding, so
  /// intermediate drag states do not fire Nominatim requests.
  static const Duration _reverseDebounceDuration = Duration(milliseconds: 600);

  final MapController _mapController = MapController();

  late final NominatimClient _geoCoder;
  late final LocationsClient _locationsClient;
  late final core_location.LocationService _locationService;

  late final TextEditingController _stateController;
  late final TextEditingController _districtController;
  late final TextEditingController _mandalController;
  late final TextEditingController _villageController;
  late final TextEditingController _pinCodeController;
  late final TextEditingController _searchController;

  double _zoom = 5;

  bool _locating = false;
  bool _permissionDenied = false;
  bool _networkError = false;
  core_location.CoreLocationAccess _access =
      core_location.CoreLocationAccess.unknown;

  bool _satellite = false;

  /// The single synchronized location-selection state.
  _LocationSelection _selection = _LocationSelection(
    latitude: _indiaCenter.latitude,
    longitude: _indiaCenter.longitude,
    source: _LocationSource.initial,
    status: _ResolutionStatus.idle,
  );

  /// Monotonic guard: every async resolution captures the current
  /// value and ignores its result once a newer action supersedes it.
  int _opId = 0;

  Timer? _reverseDebounce;
  Timer? _moveAnimation;

  /// Last LGD village the user selected (for Retry when locating it fails).
  PincodeVillage? _lastSelectedVillage;

  List<GeocodedPlace> _searchResults = const [];
  bool _searching = false;

  // ============================================================
  // PIN CODE LOOKUP
  // ============================================================

  bool _lookingUpPin = false;
  String? _pinLookupError;
  List<PincodeVillage> _pinVillages = const [];
  int _pinLookupOp = 0;
  bool _pinDirty = false;

  int _searchOp = 0;

  @override
  void initState() {
    super.initState();

    _locationsClient = widget.locationsClient ?? LocationsClient();
    _geoCoder = widget.geocoder ?? NominatimClient();
    _locationService =
        widget.locationService ?? const core_location.LocationService();

    _stateController = TextEditingController();
    _districtController = TextEditingController();
    _mandalController = TextEditingController();
    _villageController = TextEditingController();
    _pinCodeController = TextEditingController(
      text: widget.initialLocation?.pinCode ?? '',
    );
    _searchController = TextEditingController();

    final initial = widget.initialLocation;

    if (initial != null) {
      _setSelection(
        _LocationSelection(
          latitude: initial.latitude,
          longitude: initial.longitude,
          pinCode: initial.pinCode,
          state: initial.state,
          district: initial.district,
          mandal: initial.mandal,
          village: initial.village,
          source: _LocationSource.initial,
          status: _ResolutionStatus.resolved,
        ),
      );
      _zoom = 14;
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _tryUseGps();
      });
    }
  }

  @override
  void dispose() {
    _reverseDebounce?.cancel();
    _moveAnimation?.cancel();
    _searchController.dispose();
    _stateController.dispose();
    _districtController.dispose();
    _mandalController.dispose();
    _villageController.dispose();
    _pinCodeController.dispose();
    super.dispose();
  }

  // ============================================================
  // STATE SYNC
  // ============================================================

  /// Replace the synchronized selection and mirror it into the
  /// address/PIN controllers. The only write path for `_selection`.
  void _setSelection(_LocationSelection next) {
    _selection = next;
    _pinCodeController.text = next.pinCode ?? '';
    _stateController.text = next.state ?? '';
    _districtController.text = next.district ?? '';
    _mandalController.text = next.mandal ?? '';
    _villageController.text = next.village ?? '';
    _pinDirty = false;
  }

  String? _norm(String? value) {
    if (value == null) {
      return null;
    }
    final text = value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    return text.isEmpty ? null : text;
  }

  // ============================================================
  // PIN CODE LOOKUP
  // ============================================================

  /// Look up the typed PIN against the backend (LGD index first).
  /// When exactly one village matches it is applied immediately; when
  /// several match the caller chooses — never an ambiguous auto-select.
  Future<void> _lookupPin() async {
    final pin = _pinCodeController.text.trim();

    if (!RegExp(r'^\d{6}$').hasMatch(pin) || pin.startsWith('0')) {
      setState(() {
        _pinLookupError = context.l10n.t('farmPinLookupInvalid');
        _pinVillages = const [];
      });
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();

    final op = ++_pinLookupOp;

    setState(() {
      _lookingUpPin = true;
      _pinLookupError = null;
      _pinVillages = const [];
    });

    List<PincodeVillage> villages;

    try {
      villages = await _locationsClient.pincodeVillages(pin);
    } catch (_) {
      if (!mounted || op != _pinLookupOp) {
        return;
      }

      setState(() {
        _lookingUpPin = false;
        _pinLookupError = context.l10n.t('farmPinLookupFailed', {'pin': pin});
        _pinVillages = const [];
      });

      return;
    }

    if (!mounted || op != _pinLookupOp) {
      return;
    }

    setState(() {
      _lookingUpPin = false;

      if (villages.isEmpty) {
        _pinLookupError = context.l10n.t('farmPinLookupEmpty', {'pin': pin});
        _pinVillages = const [];
      } else if (villages.length == 1) {
        // Single match — not ambiguous, safe to apply.
        _pinVillages = const [];
      } else {
        _pinVillages = villages;
      }
    });

    if (villages.length == 1) {
      await _selectVillage(villages.first);
    }
  }

  Future<void> _pickPinVillage() async {
    final l10n = context.l10n;

    final chosen = await showFarmMateSearchableSheet<PincodeVillage>(
      context,
      title: l10n.t('farmSelectVillage'),
      searchHint: l10n.t('farmSearchVillageHint'),
      options: [
        for (final village in _pinVillages)
          FarmMateSelectOption(
            value: village,
            label: village.village?.trim().isNotEmpty == true
                ? village.village!
                : l10n.t('farmVillageLabel'),
            description: [village.mandal, village.district, village.state]
                .whereType<String>()
                .where((part) => part.trim().isNotEmpty)
                .join(', '),
            icon: Icons.agriculture_outlined,
          ),
      ],
    );

    if (chosen != null) {
      await _selectVillage(chosen);
    }
  }

  /// Fill state / district / mandal / village from a verified PIN
  /// record, then forward-geocode the village to move the map there.
  ///
  /// The LGD names are kept authoritative — a Nominatim label that
  /// differs never replaces them. If the village cannot be located
  /// reliably, the selection enters [conflict] and the footer lets
  /// the user place the pin manually.
  Future<void> _selectVillage(PincodeVillage village) async {
    final op = ++_opId;
    _lastSelectedVillage = village;

    setState(() {
      _setSelection(
        _LocationSelection(
          latitude: _selection.latitude,
          longitude: _selection.longitude,
          pinCode: village.pinCode,
          state: village.state,
          district: village.district,
          mandal: village.mandal,
          village: village.village,
          source: _LocationSource.villagePin,
          status: _ResolutionStatus.locatingVillage,
        ),
      );
      _pinVillages = const [];
      _pinLookupError = null;
    });

    final query = [
      village.village,
      village.mandal,
      village.district,
      village.state,
    ].where((part) => part != null && part.trim().isNotEmpty).join(', ');

    // Forward geocode using the full administrative address.
    List<GeocodedPlace> places;

    try {
      places = await _geoCoder.search(query);
    } catch (_) {
      if (!mounted || op != _opId) {
        return;
      }

      setState(() {
        _setSelection(_selection.copyWith(status: _ResolutionStatus.error));
      });
      return;
    }

    if (!mounted || op != _opId) {
      return;
    }

    final best = _bestCandidate(places, village);

    if (best == null) {
      // Village could not be located reliably — keep the official LGD
      // address but flag the coordinates as unverified. Do NOT keep
      // old coordinates silently.
      setState(() {
        _setSelection(_selection.copyWith(status: _ResolutionStatus.conflict));
      });
      return;
    }

    _animateCameraTo(LatLng(best.latitude, best.longitude), zoom: 15);

    setState(() {
      _setSelection(
        _selection.copyWith(
          latitude: best.latitude,
          longitude: best.longitude,
          status: _ResolutionStatus.resolved,
        ),
      );
    });
  }

  /// Score a geocoding candidate against the selected LGD village.
  /// A candidate is accepted only when its village agrees and it also
  /// matches at least one more admin component — enough to reject a
  /// same-named village in a different state/district.
  GeocodedPlace? _bestCandidate(
    List<GeocodedPlace> places,
    PincodeVillage village,
  ) {
    GeocodedPlace? best;
    var bestScore = 0;

    for (final place in places) {
      var score = 0;

      final villageA = _norm(place.village);
      final villageB = _norm(village.village);
      if (villageA != null && villageB != null) {
        if (villageA == villageB) {
          score += 3;
        } else if (villageA.contains(villageB) || villageB.contains(villageA)) {
          score += 2;
        }
      }

      if (_norm(place.mandal) != null &&
          _norm(place.mandal) == _norm(village.mandal)) {
        score += 2;
      }
      if (_norm(place.district) != null &&
          _norm(place.district) == _norm(village.district)) {
        score += 2;
      }
      if (_norm(place.state) != null &&
          _norm(place.state) == _norm(village.state)) {
        score += 1;
      }

      if (score > bestScore) {
        bestScore = score;
        best = place;
      }
    }

    if (best == null || bestScore < 4) {
      return null;
    }

    return best;
  }

  // ============================================================
  // GPS
  // ============================================================

  Future<void> _tryUseGps() async {
    if (_locating) {
      return;
    }

    setState(() {
      _locating = true;
      _permissionDenied = false;
      _networkError = false;
    });

    try {
      final gps = widget.gpsProvider ?? _locationService.getCurrentLocation;

      final location = await gps();

      if (!mounted) {
        return;
      }

      if (location == null) {
        final access = await _checkAccessSafe();

        if (!mounted) {
          return;
        }

        setState(() {
          _access = access;
          _permissionDenied = true;
        });
        return;
      }

      final lat = location.latitude;
      final lng = location.longitude;

      _animateCameraTo(LatLng(lat, lng), zoom: 14);

      await _resolveAddressAt(
        latitude: lat,
        longitude: lng,
        source: _LocationSource.gps,
      );
    } catch (_) {
      if (!mounted) {
        return;
      }

      final access = await _checkAccessSafe();

      if (!mounted) {
        return;
      }

      setState(() {
        _access = access;
        _networkError = true;
      });
    } finally {
      if (mounted) {
        setState(() {
          _locating = false;
        });
      }
    }
  }

  Future<core_location.CoreLocationAccess> _checkAccessSafe() async {
    try {
      return await _locationService.checkAccess().timeout(
        const Duration(seconds: 3),
        onTimeout: () => core_location.CoreLocationAccess.unknown,
      );
    } catch (_) {
      return core_location.CoreLocationAccess.unknown;
    }
  }

  Widget _buildLocationAccessAction() {
    final l10n = context.l10n;

    if (_access == core_location.CoreLocationAccess.deniedForever) {
      return TextButton(
        onPressed: () {
          _locationService.openAppSettings();
        },
        child: Text(l10n.t('farmOpenSettings')),
      );
    }

    if (_access == core_location.CoreLocationAccess.serviceDisabled) {
      return TextButton(
        onPressed: () {
          _locationService.openLocationSettings();
        },
        child: Text(l10n.t('farmTurnOnLocation')),
      );
    }

    return TextButton(onPressed: _tryUseGps, child: Text(l10n.t('retry')));
  }

  // ============================================================
  // SEARCH
  // ============================================================

  /// Search runs only on explicit submission (keyboard search action) —
  /// never automatically as the user types. This keeps Nominatim usage
  /// within its no-autocomplete policy.
  void _submitSearch() {
    final query = _searchController.text.trim();

    if (query.length < 3) {
      setState(() {
        _searchResults = const [];
      });
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();

    final op = ++_searchOp;

    setState(() {
      _searching = true;
    });

    () async {
      List<GeocodedPlace> results;

      try {
        results = await _geoCoder.search(query);
      } catch (_) {
        if (!mounted || op != _searchOp) {
          return;
        }

        setState(() {
          _searching = false;
          _searchResults = const [];
        });

        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(context.l10n.t('farmSearchUnavailable')),
              behavior: SnackBarBehavior.floating,
            ),
          );

        return;
      }

      if (!mounted || op != _searchOp) {
        return;
      }

      setState(() {
        _searchResults = results;
        _searching = false;
      });
    }();
  }

  /// A search result sets the map center, then runs the same unified
  /// reverse flow as a manual move — so the address/PIN fields are
  /// resolved and LGD-aligned, never just copied from the result.
  void _selectSearchResult(GeocodedPlace place) {
    FocusManager.instance.primaryFocus?.unfocus();

    _searchController.clear();

    setState(() {
      _searchResults = const [];
    });

    _animateCameraTo(LatLng(place.latitude, place.longitude), zoom: 15);

    _resolveAddressAt(
      latitude: place.latitude,
      longitude: place.longitude,
      source: _LocationSource.search,
    );
  }

  // ============================================================
  // MAP EVENTS
  // ============================================================

  void _onMapEvent(MapEvent event) {
    if (event is! MapEventMoveEnd) {
      return;
    }

    // Skip programmatic moves (initial place, GPS, search selection,
    // village locate animation) — they never trigger reverse geocoding.
    if (event.source == MapEventSource.mapController) {
      return;
    }

    final camera = event.camera;
    final center = camera.center;

    // Invalidate any in-flight resolution, then debounce the new one.
    _reverseDebounce?.cancel();
    ++_opId;

    setState(() {
      _zoom = camera.zoom;
      _setSelection(
        _selection.copyWith(
          latitude: center.latitude,
          longitude: center.longitude,
          source: _LocationSource.mapMove,
          status: _ResolutionStatus.resolvingAddress,
        ),
      );
    });

    _reverseDebounce = Timer(_reverseDebounceDuration, () {
      _resolveAddressAt(
        latitude: center.latitude,
        longitude: center.longitude,
        source: _LocationSource.mapMove,
      );
    });
  }

  // ============================================================
  // REVERSE GEOCODING (unified flow)
  // ============================================================

  Future<void> _resolveAddressAt({
    required double latitude,
    required double longitude,
    required _LocationSource source,
  }) async {
    final op = ++_opId;

    setState(() {
      _setSelection(
        _selection.copyWith(
          latitude: latitude,
          longitude: longitude,
          source: source,
          status: _ResolutionStatus.resolvingAddress,
        ),
      );
    });

    final place = await _resolveReverse(latitude, longitude);

    if (!mounted || op != _opId) {
      return;
    }

    if (place == null) {
      // Resolution failed — keep the last known address but block
      // confirmation until a retry or a new move succeeds.
      setState(() {
        _setSelection(_selection.copyWith(status: _ResolutionStatus.error));
      });
      return;
    }

    List<PincodeVillage> lgd;

    try {
      // Align the resolved address against the authoritative LGD index.
      lgd = await _locationsClient.adminMatch(
        state: place.state,
        district: place.district,
        mandal: place.mandal,
        village: place.village,
      );
    } catch (_) {
      if (!mounted || op != _opId) {
        return;
      }

      setState(() {
        _setSelection(_selection.copyWith(status: _ResolutionStatus.error));
      });
      return;
    }

    if (!mounted || op != _opId) {
      return;
    }

    final primary = lgd.isNotEmpty ? _primaryLgdRow(lgd, place) : null;

    // PIN decision:
    // - exactly one LGD PIN → it wins (authoritative),
    // - several LGD PINs → ask the user,
    // - none → fall back to the geocoder's postcode (may be null).
    String? pin;

    final pins = <String>{
      for (final row in lgd)
        if (row.pinCode.isNotEmpty) row.pinCode,
    }.toList();

    if (pins.length == 1) {
      pin = pins.single;
    } else if (pins.length > 1) {
      final chosen = await _offerPinChoice(pins);
      if (!mounted || op != _opId) {
        return;
      }
      pin = chosen; // null → user picked none → PIN cleared
    } else {
      pin = place.postcode;
    }

    setState(() {
      _setSelection(
        _LocationSelection(
          latitude: latitude,
          longitude: longitude,
          pinCode: pin,
          state: primary?.state ?? place.state,
          district: primary?.district ?? place.district,
          mandal: primary?.mandal ?? place.mandal,
          village: primary?.village ?? place.village,
          source: source,
          status: _ResolutionStatus.resolved,
        ),
      );
    });
  }

  /// Prefer the LGD row whose village matches the geocoder's label;
  /// otherwise the first row of the match set.
  PincodeVillage _primaryLgdRow(List<PincodeVillage> lgd, GeocodedPlace place) {
    final target = _norm(place.village);

    if (target != null) {
      for (final row in lgd) {
        if (_norm(row.village) == target) {
          return row;
        }
      }
    }

    return lgd.first;
  }

  /// A village can map to several PIN codes — surface every option.
  /// Returns the chosen PIN, or `null` when the user selects none.
  Future<String?> _offerPinChoice(List<String> pins) {
    return showDialog<String>(
      context: context,
      builder: (dialogContext) {
        final colors = dialogContext.colors;
        final l10n = dialogContext.l10n;

        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          title: Text(
            l10n.t('farmMultiplePins'),
            style: TextStyle(
              color: colors.textPrimary,
              fontWeight: FontWeight.w800,
            ),
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 300),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.t('farmMultiplePinsBody'),
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 6),
                  for (final pin in pins)
                    ListTile(
                      dense: true,
                      visualDensity: VisualDensity.compact,
                      leading: Icon(
                        Icons.pin_outlined,
                        color: colors.primaryAction,
                        size: 20,
                      ),
                      title: Text(
                        pin,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onTap: () => Navigator.pop(dialogContext, pin),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(
                l10n.t('farmNoneOfThese'),
                style: TextStyle(color: colors.textSecondary),
              ),
            ),
          ],
        );
      },
    );
  }

  // ============================================================
  // CAMERA
  // ============================================================

  /// Smoothly animate the camera to [target]. Driven by a fixed step
  /// count so it is deterministic under the test time controller.
  void _animateCameraTo(LatLng target, {double? zoom}) {
    _moveAnimation?.cancel();

    final startLat = _selection.latitude;
    final startLng = _selection.longitude;
    final startZoom = _zoom;
    final endZoom = zoom ?? _zoom;

    _zoom = endZoom;

    const steps = 28;
    var step = 0;

    void tick() {
      if (!mounted) {
        _moveAnimation = null;
        return;
      }

      step++;
      final t = (step / steps).clamp(0.0, 1.0);
      final eased = Curves.easeOutCubic.transform(t);

      final lat = startLat + (target.latitude - startLat) * eased;
      final lng = startLng + (target.longitude - startLng) * eased;
      final z = startZoom + (endZoom - startZoom) * eased;

      _mapController.move(LatLng(lat, lng), z);

      if (t >= 1.0) {
        _moveAnimation = null;
        return;
      }

      _moveAnimation = Timer(const Duration(milliseconds: 16), tick);
    }

    _moveAnimation = Timer(Duration.zero, tick);
  }

  // ============================================================
  // ZOOM
  // ============================================================

  void _zoomBy(double delta) {
    final next = (_zoom + delta).clamp(3.0, 18.0);
    _mapController.move(
      LatLng(_selection.latitude, _selection.longitude),
      next,
    );
  }

  // ============================================================
  // RETRY
  // ============================================================

  Future<GeocodedPlace?> _resolveReverse(
    double latitude,
    double longitude,
  ) async {
    try {
      return await _geoCoder.reverse(latitude: latitude, longitude: longitude);
    } catch (_) {
      return null;
    }
  }

  void _retryAddressResolution() {
    final current = _selection;
    _resolveAddressAt(
      latitude: current.latitude,
      longitude: current.longitude,
      source: current.source,
    );
  }

  void _retryVillageLocate() {
    final village = _lastSelectedVillage;
    if (village != null) {
      _selectVillage(village);
    }
  }

  // ============================================================
  // CONFIRM
  // ============================================================

  /// Confirmation is locked while resolution is in progress or while a
  /// known coordinate/address conflict remains unresolved.
  bool get _canConfirm =>
      !_locating &&
      !_lookingUpPin &&
      !_pinDirty &&
      _selection.status == _ResolutionStatus.resolved;

  void _confirm() {
    String? clean(String value) {
      final text = value.trim();
      return text.isEmpty ? null : text;
    }

    Navigator.of(context).pop(
      core_location.FarmLocationData(
        latitude: _selection.latitude,
        longitude: _selection.longitude,
        state: clean(_stateController.text),
        district: clean(_districtController.text),
        mandal: clean(_mandalController.text),
        village: clean(_villageController.text),
        pinCode: clean(_pinCodeController.text),
      ),
    );
  }

  // ============================================================
  // BUILD
  // ============================================================

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return Scaffold(
      backgroundColor: colors.systemBackground,
      appBar: AppBar(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        title: Text(
          l10n.t('farmChooseLocation'),
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
        actions: [
          IconButton(
            key: const Key('picker_satellite_toggle'),
            tooltip: _satellite
                ? l10n.t('farmStandardMap')
                : l10n.t('farmSatelliteView'),
            onPressed: () {
              setState(() {
                _satellite = !_satellite;
              });
            },
            icon: Icon(
              _satellite ? Icons.map_outlined : Icons.satellite_alt_outlined,
              color: _satellite ? colors.primaryAction : colors.textSecondary,
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          _buildSearchBar(),
          if (_searchResults.isNotEmpty) _buildSearchResults(),
          Expanded(child: _buildMap()),
          _buildBottomPanel(),
        ],
      ),
    );
  }

  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      child: TextField(
        key: const Key('picker_search_field'),
        controller: _searchController,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => _submitSearch(),
        decoration: InputDecoration(
          hintText: context.l10n.t('farmSearchAddressHint'),
          prefixIcon: const Icon(Icons.search_rounded, size: 21),
          suffixIcon: _searching
              ? const Padding(
                  padding: EdgeInsets.all(13),
                  child: SizedBox(
                    width: 17,
                    height: 17,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : _searchController.text.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.close_rounded, size: 19),
                  onPressed: _searchController.clear,
                )
              : null,
        ),
      ),
    );
  }

  Widget _buildSearchResults() {
    final colors = context.colors;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      constraints: const BoxConstraints(maxHeight: 240),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.separator),
      ),
      child: ListView.separated(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 6),
        itemCount: _searchResults.length,
        separatorBuilder: (_, _) => Divider(
          height: 1,
          thickness: 0.7,
          indent: 46,
          color: colors.separator,
        ),
        itemBuilder: (context, index) {
          final place = _searchResults[index];

          return ListTile(
            dense: true,
            leading: Icon(
              Icons.location_on_outlined,
              color: colors.primaryAction,
              size: 21,
            ),
            title: Text(
              place.displayName,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            onTap: () => _selectSearchResult(place),
          );
        },
      ),
    );
  }

  Widget _buildMap() {
    final colors = context.colors;

    return Stack(
      children: [
        FlutterMap(
          key: const Key('picker_map'),
          mapController: _mapController,
          options: MapOptions(
            initialCenter: LatLng(_selection.latitude, _selection.longitude),
            initialZoom: _zoom,
            minZoom: 3,
            maxZoom: 18,
            onMapEvent: _onMapEvent,
            interactionOptions: const InteractionOptions(
              flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
            ),
          ),
          children: [
            TileLayer(
              key: ValueKey(_satellite),
              urlTemplate: _satellite
                  ? 'https://server.arcgisonline.com/ArcGIS/rest/services/'
                        'World_Imagery/MapServer/tile/{z}/{y}/{x}'
                  : 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.farmmate.mobile',
              tileProvider: _satellite
                  ? NetworkTileProvider()
                  : NetworkTileProvider(),
            ),
            SimpleAttributionLayer(
              builder: (context) => Padding(
                padding: const EdgeInsets.all(4),
                child: Text(
                  _satellite
                      ? 'Imagery © Esri — Map data © OpenStreetMap contributors'
                      : '© OpenStreetMap contributors',
                  style: TextStyle(color: colors.textSecondary, fontSize: 10),
                ),
              ),
            ),
          ],
        ),

        // Center pin (fixed; map pans underneath).
        IgnorePointer(
          child: Center(
            child: Icon(
              Icons.location_pin,
              size: 52,
              color: colors.primaryAction.withValues(alpha: 0.9),
              shadows: [
                Shadow(
                  color: Colors.black.withValues(alpha: 0.25),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
          ),
        ),

        // Permission / network / resolution overlays.
        if (_permissionDenied) _buildOverlayBanner(),
        if (_networkError) _buildErrorBanner(),
        if (_selection.status == _ResolutionStatus.error)
          _buildAddressErrorBanner(),
        if (_selection.status == _ResolutionStatus.conflict)
          _buildConflictBanner(),
        if (_locating) _buildLocatingOverlay(),

        // Right-side controls.
        Positioned(
          right: 12,
          top: 16,
          child: Column(
            children: [
              _MapIconButton(
                key: const Key('picker_zoom_in'),
                icon: Icons.add_rounded,
                onPressed: () => _zoomBy(1),
              ),
              const SizedBox(height: 8),
              _MapIconButton(
                key: const Key('picker_zoom_out'),
                icon: Icons.remove_rounded,
                onPressed: () => _zoomBy(-1),
              ),
              const SizedBox(height: 8),
              _MapIconButton(
                key: const Key('picker_gps_button'),
                icon: Icons.my_location_rounded,
                color: colors.primaryAction,
                onPressed: _locating ? null : _tryUseGps,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildLocatingOverlay() {
    return Container(
      color: Colors.black.withValues(alpha: 0.18),
      child: Center(
        child: SizedBox(
          width: 34,
          height: 34,
          child: CircularProgressIndicator(
            strokeWidth: 3,
            color: context.colors.primaryAction,
          ),
        ),
      ),
    );
  }

  Widget _buildOverlayBanner() {
    final colors = context.colors;

    return Positioned(
      left: 16,
      right: 16,
      bottom: 14,
      child: Material(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        elevation: 2,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(
                Icons.location_off_outlined,
                color: colors.critical,
                size: 21,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  context.l10n.t('farmLocationPermissionBody'),
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 12.5,
                    height: 1.35,
                  ),
                ),
              ),
              _buildLocationAccessAction(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildErrorBanner() {
    final colors = context.colors;

    return Positioned(
      left: 16,
      right: 16,
      bottom: 14,
      child: Material(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        elevation: 2,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(Icons.cloud_off_outlined, color: colors.critical, size: 21),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  context.l10n.t('farmLocationFailed'),
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 12.5,
                    height: 1.35,
                  ),
                ),
              ),
              _buildLocationAccessAction(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAddressErrorBanner() {
    final colors = context.colors;

    return Positioned(
      left: 16,
      right: 16,
      bottom: 14,
      child: Material(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        elevation: 2,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(Icons.cloud_off_outlined, color: colors.critical, size: 21),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  context.l10n.t('farmAddressFailed'),
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 12.5,
                    height: 1.35,
                  ),
                ),
              ),
              TextButton(
                onPressed: _retryAddressResolution,
                child: Text(context.l10n.t('retry')),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildConflictBanner() {
    final colors = context.colors;
    final l10n = context.l10n;
    final village = _lastSelectedVillage?.village;

    return Positioned(
      left: 16,
      right: 16,
      bottom: 14,
      child: Material(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        elevation: 2,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(
                Icons.edit_location_alt_outlined,
                color: colors.warning,
                size: 21,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  village != null
                      ? l10n.t('farmVillageConflict', {'village': village})
                      : l10n.t('farmVillageConflictGeneric'),
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 12.5,
                    height: 1.35,
                  ),
                ),
              ),
              TextButton(
                onPressed: _retryVillageLocate,
                child: Text(l10n.t('retry')),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomPanel() {
    final colors = context.colors;
    final l10n = context.l10n;

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.separator)),
      ),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          // Keep the panel within ~60% of the screen so short displays
          // never overflow with the address fields + CTA visible.
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.60,
          ),
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    if (_selection.status == _ResolutionStatus.resolvingAddress)
                      const Padding(
                        padding: EdgeInsets.only(right: 8),
                        child: SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    else
                      Icon(
                        Icons.place_outlined,
                        color: colors.primaryAction,
                        size: 17,
                      ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${_selection.latitude.toStringAsFixed(5)}, '
                        '${_selection.longitude.toStringAsFixed(5)}',
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Flexible(
                      child: Text(
                        l10n.t('farmMoveMap'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textTertiary,
                          fontSize: 10.5,
                        ),
                      ),
                    ),
                  ],
                ),

                if (_selection.status == _ResolutionStatus.locatingVillage) ...[
                  const SizedBox(height: 10),
                  _buildInlineStatus(l10n.t('farmLocatingVillage')),
                ],

                if (_selection.status ==
                    _ResolutionStatus.resolvingAddress) ...[
                  const SizedBox(height: 10),
                  _buildInlineStatus(l10n.t('farmFetchingAddress')),
                ],

                const SizedBox(height: 12),

                TextField(
                  key: const Key('picker_pin_field'),
                  controller: _pinCodeController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(6),
                  ],
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _lookupPin(),
                  onChanged: (value) {
                    setState(() {
                      _pinLookupOp++;
                      _pinVillages = const [];
                      _pinLookupError = null;
                      _pinDirty =
                          value.trim().isNotEmpty &&
                          value.trim() != (_selection.pinCode ?? '');
                    });
                  },
                  decoration: InputDecoration(
                    labelText: l10n.t('farmPinCodeLabel'),
                    hintText: l10n.t('farmPinCodeHintLong'),
                    isDense: true,
                    prefixIcon: const Icon(Icons.pin_outlined, size: 20),
                    suffixIcon: _lookingUpPin
                        ? const Padding(
                            padding: EdgeInsets.all(13),
                            child: SizedBox(
                              width: 17,
                              height: 17,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : IconButton(
                            icon: const Icon(Icons.search_rounded, size: 20),
                            tooltip: l10n.t('farmLookUpPin'),
                            onPressed: _lookupPin,
                          ),
                  ),
                ),

                if (_pinLookupError != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: colors.warning.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          color: colors.warning,
                          size: 17,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            _pinLookupError!,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 11.5,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                if (_pinVillages.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      key: const Key('picker_pin_villages_button'),
                      onPressed: _pickPinVillage,
                      icon: const Icon(Icons.location_city_rounded, size: 18),
                      label: Text(
                        l10n.t('farmPinVillagesMatch', {
                          'count': _pinVillages.length,
                        }),
                      ),
                    ),
                  ),
                ],

                const SizedBox(height: 10),

                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('picker_state_field'),
                        controller: _stateController,
                        textCapitalization: TextCapitalization.words,
                        decoration: InputDecoration(
                          labelText: l10n.t('farmStateLabel'),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        key: const Key('picker_district_field'),
                        controller: _districtController,
                        textCapitalization: TextCapitalization.words,
                        decoration: InputDecoration(
                          labelText: l10n.t('farmDistrictLabel'),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 10),

                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('picker_mandal_field'),
                        controller: _mandalController,
                        textCapitalization: TextCapitalization.words,
                        decoration: InputDecoration(
                          labelText: l10n.t('farmMandalLabel'),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        key: const Key('picker_village_field'),
                        controller: _villageController,
                        textCapitalization: TextCapitalization.words,
                        decoration: InputDecoration(
                          labelText: l10n.t('farmVillageLabel'),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),

                if (_hasMissingAddressParts) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: colors.warning.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.edit_location_alt_outlined,
                          color: colors.warning,
                          size: 17,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            l10n.t('farmMissingAddressParts'),
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 11.5,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 14),

                SizedBox(
                  height: 50,
                  child: ElevatedButton.icon(
                    key: const Key('picker_confirm_button'),
                    onPressed: _canConfirm ? _confirm : null,
                    icon: const Icon(
                      Icons.check_circle_outline_rounded,
                      size: 20,
                    ),
                    label: Text(l10n.t('farmConfirmLocation')),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInlineStatus(String message) {
    return Row(
      children: [
        const SizedBox(
          width: 14,
          height: 14,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            message,
            style: TextStyle(
              color: context.colors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  /// True when any of the four required address parts is still empty
  /// (geocoding often misses mandal/village for Indian hamlets).
  bool get _hasMissingAddressParts =>
      _stateController.text.trim().isEmpty ||
      _districtController.text.trim().isEmpty ||
      _mandalController.text.trim().isEmpty ||
      _villageController.text.trim().isEmpty;
}

class _MapIconButton extends StatelessWidget {
  const _MapIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.color,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Material(
      color: colors.surface,
      shape: const CircleBorder(),
      elevation: 2,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.all(9),
          child: Icon(
            icon,
            size: 21,
            color: onPressed == null
                ? colors.textTertiary
                : (color ?? colors.textPrimary),
          ),
        ),
      ),
    );
  }
}
