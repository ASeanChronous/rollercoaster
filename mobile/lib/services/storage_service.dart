import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../models/watchlist_model.dart';
import '../models/service_model.dart';

class StorageService {
  static const String _keyBaseUrl = 'api_base_url';
  static const String _keyDeviceId = 'device_id';
  static const String _keyZip = 'saved_zip';
  static const String _keyState = 'saved_state';
  static const String _keyFavorites = 'favorite_services';
  static const String _keyWatchlist = 'watchlist_locations';
  // v2: earlier builds could cache built-in sample outages as if they were
  // live, so the old keys are discarded on startup (see init).
  static const String _keyCachedServices = 'cached_services_v2';
  static const String _keyCachedTimestamp = 'cached_services_v2_timestamp';
  static const List<String> _legacyCacheKeys = ['cached_services_data', 'cached_services_timestamp'];
  static const String _keyPendingReports = 'pending_reports';
  static const String _keyMapProvider = 'map_tile_provider';
  static const String _keyMapApiKey = 'map_tile_api_key';

  late SharedPreferences _prefs;

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    // Ensure anonymous device ID exists
    if (!_prefs.containsKey(_keyDeviceId)) {
      final newId = const Uuid().v4();
      await _prefs.setString(_keyDeviceId, newId);
    }
    for (final key in _legacyCacheKeys) {
      await _prefs.remove(key);
    }
  }

  String get baseUrl => _prefs.getString(_keyBaseUrl) ?? 'https://rollercoaster-outages.fly.dev'; // Production default, customizable in Settings
  Future<void> setBaseUrl(String url) async => await _prefs.setString(_keyBaseUrl, url);

  String get deviceId => _prefs.getString(_keyDeviceId) ?? 'anonymous-device';

  /// 'server' (default) follows the tile provider the Rollercoaster server
  /// configures; anything else is the user's own choice in Settings.
  String get mapProvider => _prefs.getString(_keyMapProvider) ?? 'server';
  Future<void> setMapProvider(String provider) async => await _prefs.setString(_keyMapProvider, provider);

  String get mapApiKey => _prefs.getString(_keyMapApiKey) ?? '';
  Future<void> setMapApiKey(String key) async => await _prefs.setString(_keyMapApiKey, key);

  static const String esriUrl =
      'https://server.arcgisonline.com/ArcGIS/rest/services/Canvas/World_Dark_Gray_Base/MapServer/tile/{z}/{y}/{x}';
  static const String esriAttribution = 'Esri, HERE, Garmin, © OpenStreetMap contributors';

  /// The user's own tile choice, or null to use the server's.
  ({String url, String attribution})? get userTiles {
    final key = mapApiKey.trim();
    switch (mapProvider) {
      case 'cartodb':
        return key.isEmpty
            ? null
            : (url: 'https://a.basemaps.cartocdn.com/dark_all/{z}/{x}/{y}.png?api_key=$key', attribution: '© CARTO © OpenStreetMap contributors');
      case 'maptiler':
        return key.isEmpty
            ? null
            : (url: 'https://api.maptiler.com/maps/streets-v2/{z}/{x}/{y}.png?key=$key', attribution: '© MapTiler © OpenStreetMap contributors');
      case 'mapbox':
        return key.isEmpty
            ? null
            : (url: 'https://api.mapbox.com/styles/v1/mapbox/dark-v11/tiles/{z}/{x}/{y}?access_token=$key', attribution: '© Mapbox © OpenStreetMap contributors');
      case 'osm':
        return (url: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', attribution: '© OpenStreetMap contributors');
      case 'esri':
        return (url: esriUrl, attribution: esriAttribution);
      default:
        return null;
    }
  }

  String? get savedZip => _prefs.getString(_keyZip);
  Future<void> setSavedZip(String? zip) async {
    if (zip == null || zip.isEmpty) {
      await _prefs.remove(_keyZip);
    } else {
      await _prefs.setString(_keyZip, zip);
    }
  }

  String? get savedState => _prefs.getString(_keyState);
  Future<void> setSavedState(String? state) async {
    if (state == null || state.isEmpty) {
      await _prefs.remove(_keyState);
    } else {
      await _prefs.setString(_keyState, state);
    }
  }

  List<String> get favorites => _prefs.getStringList(_keyFavorites) ?? [];
  Future<void> toggleFavorite(String slug) async {
    final list = favorites;
    if (list.contains(slug)) {
      list.remove(slug);
    } else {
      list.add(slug);
    }
    await _prefs.setStringList(_keyFavorites, list);
  }

  bool isFavorite(String slug) => favorites.contains(slug);

  List<WatchlistLocation> get watchlist {
    // Starts empty: only places the user added.
    final raw = _prefs.getStringList(_keyWatchlist);
    if (raw == null || raw.isEmpty) return [];
    return raw
        .map((str) => WatchlistLocation.fromJson(json.decode(str) as Map<String, dynamic>))
        .toList();
  }

  Future<void> saveWatchlistLocation(WatchlistLocation location) async {
    final list = watchlist;
    final index = list.indexWhere((l) => l.id == location.id);
    if (index >= 0) {
      list[index] = location;
    } else {
      list.add(location);
    }
    await _saveWatchlistList(list);
  }

  Future<void> deleteWatchlistLocation(String id) async {
    final list = watchlist;
    list.removeWhere((l) => l.id == id);
    await _saveWatchlistList(list);
  }

  Future<void> _saveWatchlistList(List<WatchlistLocation> list) async {
    final strings = list.map((l) => json.encode(l.toJson())).toList();
    await _prefs.setStringList(_keyWatchlist, strings);
  }

  Future<void> cacheServices(List<ServiceSummary> services) async {
    final list = services.map((s) => s.toJson()).toList();
    await _prefs.setString(_keyCachedServices, json.encode(list));
    await _prefs.setInt(_keyCachedTimestamp, DateTime.now().millisecondsSinceEpoch);
  }

  List<ServiceSummary>? getCachedServices() {
    final raw = _prefs.getString(_keyCachedServices);
    if (raw == null || raw.isEmpty) return null;
    try {
      final list = json.decode(raw) as List<dynamic>;
      return list.map((item) => ServiceSummary.fromJson(item as Map<String, dynamic>)).toList();
    } catch (_) {
      return null;
    }
  }

  DateTime? get lastCachedTime {
    final ts = _prefs.getInt(_keyCachedTimestamp);
    return ts != null ? DateTime.fromMillisecondsSinceEpoch(ts) : null;
  }

  /// Reports that couldn't be sent because the phone was offline. Sent the
  /// next time the app reaches the server.
  List<PendingReport> get pendingReports {
    final raw = _prefs.getStringList(_keyPendingReports) ?? [];
    final out = <PendingReport>[];
    for (final item in raw) {
      try {
        out.add(PendingReport.fromJson(json.decode(item) as Map<String, dynamic>));
      } catch (_) {
        // Skip a corrupt entry rather than losing the rest.
      }
    }
    return out;
  }

  Future<void> setPendingReports(List<PendingReport> reports) async {
    await _prefs.setStringList(_keyPendingReports, reports.map((r) => json.encode(r.toJson())).toList());
  }

  Future<void> addPendingReport(PendingReport report) async {
    // Keep the queue small; old offline reports stop being useful quickly.
    final list = [...pendingReports, report];
    await setPendingReports(list.length > 20 ? list.sublist(list.length - 20) : list);
  }
}

class PendingReport {
  final String serviceSlug;
  final String problemType;
  final String zip;
  final String comment;
  final DateTime createdAt;

  PendingReport({
    required this.serviceSlug,
    required this.problemType,
    required this.zip,
    required this.comment,
    required this.createdAt,
  });

  /// Reports older than this describe a past outage, not a current one.
  static const Duration maxAge = Duration(hours: 2);

  bool isStale(DateTime now) => now.difference(createdAt) > maxAge;

  factory PendingReport.fromJson(Map<String, dynamic> j) => PendingReport(
        serviceSlug: j['serviceSlug'] as String,
        problemType: j['problemType'] as String,
        zip: j['zip'] as String,
        comment: j['comment'] as String? ?? '',
        createdAt: DateTime.fromMillisecondsSinceEpoch(j['createdAt'] as int),
      );

  Map<String, dynamic> toJson() => {
        'serviceSlug': serviceSlug,
        'problemType': problemType,
        'zip': zip,
        'comment': comment,
        'createdAt': createdAt.millisecondsSinceEpoch,
      };
}
