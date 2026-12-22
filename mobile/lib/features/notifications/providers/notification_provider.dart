import 'package:flutter/foundation.dart';

import '../../../core/offline/offline_cache_store.dart';
import '../../../core/session/session_scoped_notifier.dart';
import '../data/models/notification_model.dart';
import '../data/models/notification_preferences_model.dart';
import '../data/notification_repository.dart';

enum NotificationFilter { all, unread }

/// In-app notification centre state.
///
/// The backend notification records are authoritative: this provider only
/// caches the last server response and updates the read flag after the
/// server confirms it.
class NotificationProvider extends ChangeNotifier
    with SessionScopedChangeNotifier {
  NotificationProvider({
    NotificationRepository? repository,
    OfflineCacheStore? cache,
  }) : _repository = repository ?? NotificationRepository(),
       _cache = cache ?? OfflineCacheStore.shared {
    initSessionScope();
  }

  final OfflineCacheStore _cache;
  bool _fromCache = false;
  DateTime? _lastSyncedAt;

  DateTime? get lastSyncedAt => _lastSyncedAt;

  int _epoch = 0;
  int _revision = 0;
  int _marking = 0;
  bool _readingBadge = false;
  bool _listStale = false;

  final NotificationRepository _repository;

  List<AppNotification> _notifications = const [];
  int _unreadCount = 0;
  bool _loading = false;
  bool _markingAll = false;
  String? _error;
  NotificationFilter _filter = NotificationFilter.all;

  NotificationPreferencesModel? _preferences;
  bool _loadingPreferences = false;
  bool _savingPreferences = false;
  String? _preferencesError;

  List<AppNotification> get notifications => _notifications;
  int get unreadCount => _unreadCount;
  bool get isLoading => _loading;
  bool get isMarkingAll => _markingAll;
  String? get error => _error;
  NotificationFilter get filter => _filter;

  NotificationPreferencesModel? get preferences => _preferences;
  bool get isLoadingPreferences => _loadingPreferences;
  bool get isSavingPreferences => _savingPreferences;
  String? get preferencesError => _preferencesError;

  bool get isEmpty => _notifications.isEmpty;

  /// True when the centre is showing restored offline data.
  bool get isUsingCachedData => _fromCache;

  List<AppNotification> get filtered {
    if (_filter == NotificationFilter.unread) {
      return _notifications.where((item) => !item.isRead).toList();
    }

    return _notifications;
  }

  void setFilter(NotificationFilter filter) {
    if (_filter == filter) return;

    _filter = filter;
    notifyListeners();
  }

  Future<void> refreshBadge() async {
    if (_readingBadge || _loading || _markingAll || _marking > 0) return;
    _readingBadge = true;
    _listStale = true;
    final epoch = _epoch;
    final revision = _revision;
    try {
      final count = await _repository.unreadCount();
      if (epoch != _epoch || revision != _revision || count == _unreadCount) {
        return;
      }
      _unreadCount = count;
      notifyListeners();
    } catch (_) {
      // Keep the last count. Opening the centre retries the full list.
    } finally {
      if (epoch == _epoch) _readingBadge = false;
    }
  }

  Future<void> load({bool forceRefresh = false}) async {
    if (_loading || _markingAll || _marking > 0) return;

    if (_notifications.isNotEmpty && !forceRefresh && !_listStale) {
      return;
    }

    final epoch = _epoch;
    final revision = ++_revision;

    if (_notifications.isEmpty) {
      await _restoreCache(epoch, revision);
    }

    _loading = true;
    _error = null;
    notifyListeners();

    try {
      final results = await Future.wait<Object>([
        _repository.list(),
        _repository.unreadCount(),
      ]);

      if (epoch != _epoch || revision != _revision) return;
      _listStale = false;
      _notifications = results[0] as List<AppNotification>;
      _unreadCount = results[1] as int;
      await _saveCache(epoch, revision);
    } catch (error) {
      if (epoch != _epoch || revision != _revision) return;
      _error = error.toString().replaceFirst('Exception: ', '');
    } finally {
      if (epoch == _epoch) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  Future<void> markRead(AppNotification notification) async {
    if (notification.isRead ||
        _markingAll ||
        !_notifications.any((n) => n.id == notification.id && !n.isRead)) {
      return;
    }
    final epoch = _epoch;
    _revision++;
    _marking++;

    // Optimistic flag, rolled back if the server rejects it.
    _replace(notification.copyWith(isRead: true));
    _unreadCount = (_unreadCount - 1).clamp(0, 1 << 31);
    notifyListeners();

    try {
      await _repository.markRead(notification.id);
      await _saveCache(epoch, _revision);
    } catch (_) {
      if (epoch != _epoch) return;
      _replace(notification);
      _unreadCount++;
      notifyListeners();
    } finally {
      if (epoch == _epoch) _marking--;
    }
  }

  Future<void> markAllRead() async {
    if (_markingAll || _marking > 0 || _unreadCount == 0) return;
    final epoch = _epoch;
    _revision++;

    _markingAll = true;
    notifyListeners();

    try {
      await _repository.markAllRead();
      if (epoch != _epoch) return;

      _notifications = _notifications
          .map((item) => item.copyWith(isRead: true))
          .toList();
      _unreadCount = 0;
      await _saveCache(epoch, _revision);
    } catch (error) {
      if (epoch != _epoch) return;
      _error = error.toString().replaceFirst('Exception: ', '');
    } finally {
      if (epoch == _epoch) {
        _markingAll = false;
        notifyListeners();
      }
    }
  }

  void _replace(AppNotification updated) {
    _notifications = _notifications
        .map((item) => item.id == updated.id ? updated : item)
        .toList();
  }

  /// Clears account-specific state on logout (never leaves the previous
  /// account's notifications or preferences in memory).
  void reset() {
    resetForSessionChange();
    notifyListeners();
  }

  @override
  void dispose() {
    _epoch++;
    super.dispose();
  }

  Future<void> _restoreCache(int epoch, int revision) async {
    final accountId = _cache.currentAccountId;
    if (accountId == null) return;

    final record = await _cache.read(
      accountId: accountId,
      resourceType: 'notification_centre',
      resourceId: 'latest',
    );

    if (record == null || epoch != _epoch || revision != _revision) return;

    try {
      final items = record.data['items'];
      if (items is! List) return;

      _notifications = [
        for (final item in items)
          if (item is Map)
            AppNotification.fromJson(item.cast<String, dynamic>()),
      ];
      final unread = record.data['unread_count'];
      _unreadCount = unread is num ? unread.toInt() : 0;
      _fromCache = true;
      _lastSyncedAt = record.syncedAt;
      notifyListeners();
    } catch (_) {
      // Corrupt payload: the server refresh repairs it.
    }
  }

  Future<void> _saveCache(int epoch, int revision) async {
    final accountId = _cache.currentAccountId;
    if (accountId == null || epoch != _epoch || revision != _revision) return;

    try {
      await _cache.write(
        accountId: accountId,
        resourceType: 'notification_centre',
        resourceId: 'latest',
        data: {
          'items': [for (final item in _notifications) item.toJson()],
          'unread_count': _unreadCount,
        },
      );
      _lastSyncedAt = DateTime.now();
    } catch (_) {
      // Best effort.
    }
  }

  @override
  void resetForSessionChange() {
    _epoch++;
    _marking = 0;
    _readingBadge = _listStale = _loading = _markingAll = false;
    _loadingPreferences = _savingPreferences = false;
    _notifications = const [];
    _unreadCount = 0;
    _preferences = null;
    _error = null;
    _preferencesError = null;
    _filter = NotificationFilter.all;
    _fromCache = false;
  }

  // ============================================================
  // PREFERENCES
  // ============================================================

  Future<void> loadPreferences({bool forceRefresh = false}) async {
    if (_loadingPreferences || _savingPreferences) return;
    final epoch = _epoch;

    if (_preferences != null && !forceRefresh) return;

    _loadingPreferences = true;
    _preferencesError = null;
    notifyListeners();

    try {
      final preferences = await _repository.getPreferences();
      if (epoch == _epoch) _preferences = preferences;
    } catch (error) {
      if (epoch != _epoch) return;
      _preferencesError = error.toString().replaceFirst('Exception: ', '');
    } finally {
      if (epoch == _epoch) {
        _loadingPreferences = false;
        notifyListeners();
      }
    }
  }

  /// Optimistically applies [next], persists only the changed fields and
  /// rolls back to the last server-confirmed values on failure.
  Future<bool> savePreferences(NotificationPreferencesModel next) async {
    final previous = _preferences;

    if (previous == null) return false;

    final changes = previous.diff(next);

    if (changes.isEmpty) return true;

    if (_savingPreferences || _loadingPreferences) return false;
    final epoch = _epoch;

    _preferences = next;
    _savingPreferences = true;
    _preferencesError = null;
    notifyListeners();

    try {
      final preferences = await _repository.updatePreferences(changes);
      if (epoch != _epoch) return false;
      _preferences = preferences;
      return true;
    } catch (error) {
      if (epoch != _epoch) return false;
      _preferences = previous;
      _preferencesError = error.toString().replaceFirst('Exception: ', '');
      return false;
    } finally {
      if (epoch == _epoch) {
        _savingPreferences = false;
        notifyListeners();
      }
    }
  }
}
