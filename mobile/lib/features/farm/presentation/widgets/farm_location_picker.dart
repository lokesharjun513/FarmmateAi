import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/location/geocoding_client.dart';
import '../../../../core/location/location_service.dart' as core_location;

/// ============================================================
/// FARM LOCATION PICKER
/// ============================================================
///
/// Full-screen interactive map for choosing a farm's coordinates.
///
/// - OpenStreetMap tiles + optional Esri satellite layer
/// - Nominatim geocoding (search + reverse); Indian admin mapping
/// - movable center pin, zoom controls, GPS button
/// - automatic address filling with manual correction allowed
/// - never invents missing village/mandal/district/state values
///
/// Returns a [core_location.FarmLocationData] via [Navigator.pop]
/// when the user confirms. `null` means the user cancelled.
class FarmLocationPicker extends StatefulWidget {
  const FarmLocationPicker({
    super.key,
    this.initialLocation,
    this.gpsProvider,
  });

  final core_location.FarmLocationData? initialLocation;

  /// Injectable GPS source (defaults to device [core_location.LocationService]).
  final Future<core_location.FarmLocationData?> Function()? gpsProvider;

  /// Pushes the picker full-screen; resolves to the picked location
  /// or `null` if cancelled.
  static Future<core_location.FarmLocationData?> open(
    BuildContext context, {
    core_location.FarmLocationData? initialLocation,
    Future<core_location.FarmLocationData?> Function()? gpsProvider,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<core_location.FarmLocationData>(
        fullscreenDialog: true,
        builder: (_) => FarmLocationPicker(
          initialLocation: initialLocation,
          gpsProvider: gpsProvider,
        ),
      ),
    );
  }

  @override
  State<FarmLocationPicker> createState() => _FarmLocationPickerState();
}

class _FarmLocationPickerState extends State<FarmLocationPicker> {
  static const LatLng _indiaCenter = LatLng(20.5937, 78.9629);

  final MapController _mapController = MapController();
  final _geoCoder = NominatimClient();

  late final TextEditingController _stateController;
  late final TextEditingController _districtController;
  late final TextEditingController _mandalController;
  late final TextEditingController _villageController;
  late final TextEditingController _searchController;

  LatLng _center = _indiaCenter;
  double _zoom = 5;

  bool _userPicked = false;
  bool _locating = false;
  bool _resolvingAddress = false;
  bool _permissionDenied = false;
  bool _networkError = false;

  bool _satellite = false;

  /// True when any of the four required address parts is still empty
  /// (geocoding often misses mandal/village for Indian hamlets).
  bool get _hasMissingAddressParts =>
      _stateController.text.trim().isEmpty ||
      _districtController.text.trim().isEmpty ||
      _mandalController.text.trim().isEmpty ||
      _villageController.text.trim().isEmpty;

  List<GeocodedPlace> _searchResults = const [];
  bool _searching = false;

  @override
  void initState() {
    super.initState();

    _stateController = TextEditingController();
    _districtController = TextEditingController();
    _mandalController = TextEditingController();
    _villageController = TextEditingController();
    _searchController = TextEditingController();

    final initial = widget.initialLocation;

    if (initial != null) {
      _center = LatLng(initial.latitude, initial.longitude);
      _zoom = 14;
      _userPicked = true;

      _stateController.text = initial.state ?? '';
      _districtController.text = initial.district ?? '';
      _mandalController.text = initial.mandal ?? '';
      _villageController.text = initial.village ?? '';
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _tryUseGps();
      });
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _stateController.dispose();
    _districtController.dispose();
    _mandalController.dispose();
    _villageController.dispose();
    super.dispose();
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
      final gps = widget.gpsProvider ??
          () => const core_location.LocationService().getCurrentLocation();

      final location = await gps();

      if (!mounted) {
        return;
      }

      if (location == null) {
        setState(() {
          _permissionDenied = true;
        });
        return;
      }

      setState(() {
        _center = LatLng(location.latitude, location.longitude);
        _zoom = 14;
        _userPicked = true;
        _stateController.text = location.state ?? '';
        _districtController.text = location.district ?? '';
        _mandalController.text = location.mandal ?? '';
        _villageController.text = location.village ?? '';
      });

      _mapController.move(_center, _zoom);
    } catch (_) {
      if (!mounted) {
        return;
      }

      setState(() {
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

    setState(() {
      _searching = true;
    });

    () async {
      final results = await _geoCoder.search(query);

      if (!mounted) {
        return;
      }

      setState(() {
        _searchResults = results;
        _searching = false;
      });
    }();
  }

  void _selectSearchResult(GeocodedPlace place) {
    FocusManager.instance.primaryFocus?.unfocus();

    _searchController.clear();

    setState(() {
      _searchResults = const [];
      _center = LatLng(place.latitude, place.longitude);
      _zoom = 15;
      _userPicked = true;
      _stateController.text = place.state ?? '';
      _districtController.text = place.district ?? '';
      _mandalController.text = place.mandal ?? '';
      _villageController.text = place.village ?? '';
    });

    _mapController.move(_center, _zoom);
  }

  // ============================================================
  // MAP EVENTS
  // ============================================================

  void _onMapEvent(MapEvent event) {
    if (event is! MapEventMoveEnd) {
      return;
    }

    // Skip programmatic moves (initial place, GPS, search selection).
    if (event.source == MapEventSource.mapController) {
      return;
    }

    final camera = event.camera;

    setState(() {
      _center = camera.center;
      _zoom = camera.zoom;
      _userPicked = true;
    });

    _reverseGeocodeCenter();
  }

  Future<void> _reverseGeocodeCenter() async {
    setState(() {
      _resolvingAddress = true;
    });

    final place = await _geoCoder.reverse(
      latitude: _center.latitude,
      longitude: _center.longitude,
    );

    if (!mounted || place == null) {
      if (mounted) {
        setState(() {
          _resolvingAddress = false;
        });
      }
      return;
    }

    setState(() {
      _stateController.text = place.state ?? '';
      _districtController.text = place.district ?? '';
      _mandalController.text = place.mandal ?? '';
      _villageController.text = place.village ?? '';
      _resolvingAddress = false;
    });
  }

  // ============================================================
  // ZOOM
  // ============================================================

  void _zoomBy(double delta) {
    final next = (_zoom + delta).clamp(3.0, 18.0);
    _mapController.move(_center, next);
  }

  // ============================================================
  // CONFIRM
  // ============================================================

  void _confirm() {
    String? clean(String value) {
      final text = value.trim();
      return text.isEmpty ? null : text;
    }

    Navigator.of(context).pop(
      core_location.FarmLocationData(
        latitude: _center.latitude,
        longitude: _center.longitude,
        state: clean(_stateController.text),
        district: clean(_districtController.text),
        mandal: clean(_mandalController.text),
        village: clean(_villageController.text),
      ),
    );
  }

  // ============================================================
  // BUILD
  // ============================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundLight,
      appBar: AppBar(
        backgroundColor: AppColors.surfaceLight,
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Choose farm location',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
        actions: [
          IconButton(
            key: const Key('picker_satellite_toggle'),
            tooltip: _satellite ? 'Standard map' : 'Satellite view',
            onPressed: () {
              setState(() {
                _satellite = !_satellite;
              });
            },
            icon: Icon(
              _satellite ? Icons.map_outlined : Icons.satellite_alt_outlined,
              color: _satellite ? AppColors.primary : AppColors.textSecondary,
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
          hintText: 'Search village, town, or address',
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
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      constraints: const BoxConstraints(maxHeight: 240),
      decoration: BoxDecoration(
        color: AppColors.surfaceLight,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderLight),
        boxShadow: [
          BoxShadow(
            color: AppColors.primaryDark.withValues(alpha: 0.08),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ListView.separated(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 6),
        itemCount: _searchResults.length,
        separatorBuilder: (_, _) => const Divider(
          height: 1,
          thickness: 0.7,
          indent: 46,
          color: AppColors.borderLight,
        ),
        itemBuilder: (context, index) {
          final place = _searchResults[index];

          return ListTile(
            dense: true,
            leading: const Icon(
              Icons.location_on_outlined,
              color: AppColors.primary,
              size: 21,
            ),
            title: Text(
              place.displayName,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.textPrimary,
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
    return Stack(
      children: [
        FlutterMap(
          key: const Key('picker_map'),
          mapController: _mapController,
          options: MapOptions(
            initialCenter: _center,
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
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 10,
                  ),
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
              color: AppColors.primary.withValues(alpha: 0.9),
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

        // Permission / network overlays.
        if (_permissionDenied) _buildOverlayBanner(),
        if (_networkError) _buildErrorBanner(),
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
                color: AppColors.primary,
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
      child: const Center(
        child: SizedBox(
          width: 34,
          height: 34,
          child: CircularProgressIndicator(
            strokeWidth: 3,
            color: AppColors.primary,
          ),
        ),
      ),
    );
  }

  Widget _buildOverlayBanner() {
    return Positioned(
      left: 16,
      right: 16,
      bottom: 14,
      child: Material(
        color: AppColors.surfaceLight,
        borderRadius: BorderRadius.circular(16),
        elevation: 2,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              const Icon(
                Icons.location_off_outlined,
                color: AppColors.error,
                size: 21,
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Location permission is needed to find your position. '
                  'You can still search and drop the pin manually.',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 12.5,
                    height: 1.35,
                  ),
                ),
              ),
              TextButton(
                onPressed: _tryUseGps,
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildErrorBanner() {
    return Positioned(
      left: 16,
      right: 16,
      bottom: 14,
      child: Material(
        color: AppColors.surfaceLight,
        borderRadius: BorderRadius.circular(16),
        elevation: 2,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              const Icon(
                Icons.cloud_off_outlined,
                color: AppColors.error,
                size: 21,
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Could not find your location. Check network/GPS and retry.',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 12.5,
                    height: 1.35,
                  ),
                ),
              ),
              TextButton(
                onPressed: _tryUseGps,
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomPanel() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceLight,
        border: const Border(top: BorderSide(color: AppColors.borderLight)),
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
              if (_resolvingAddress)
                const Padding(
                  padding: EdgeInsets.only(right: 8),
                  child: SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else
                const Icon(
                  Icons.place_outlined,
                  color: AppColors.primary,
                  size: 17,
                ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${_center.latitude.toStringAsFixed(5)}, '
                  '${_center.longitude.toStringAsFixed(5)}',
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const Text(
                'Move the map to adjust',
                style: TextStyle(
                  color: AppColors.textHint,
                  fontSize: 10.5,
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('picker_state_field'),
                  controller: _stateController,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'State',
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
                  decoration: const InputDecoration(
                    labelText: 'District',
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
                  decoration: const InputDecoration(
                    labelText: 'Mandal',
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
                  decoration: const InputDecoration(
                    labelText: 'Village',
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),

          if (_hasMissingAddressParts) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: AppColors.warning.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.edit_location_alt_outlined,
                    color: AppColors.warning,
                    size: 17,
                  ),
                  SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      'Some address details could not be auto-detected. '
                      'Please fill the empty fields above.',
                      style: TextStyle(
                        color: AppColors.textPrimary,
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
              onPressed: _userPicked ? _confirm : null,
              icon: const Icon(Icons.check_circle_outline_rounded, size: 20),
              label: const Text('Confirm this location'),
            ),
          ),
              ],
            ),
          ),
        ),
      ),
    );
  }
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
    return Material(
      color: AppColors.surfaceLight,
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
            color: onPressed == null ? AppColors.textHint : (color ?? AppColors.textPrimary),
          ),
        ),
      ),
    );
  }
}
