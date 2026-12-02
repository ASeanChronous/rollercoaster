import 'package:flutter/material.dart';
import '../models/service_model.dart';
import '../services/api_service.dart';
import '../services/storage_service.dart';
import '../models/watchlist_model.dart';
import '../models/weather_alert_model.dart';

class AppState extends ChangeNotifier {
  final StorageService storage;
  late ApiService api;

  String _selectedCategory = 'all';
  String _searchQuery = '';
  String? _zip;
  String? _state;
  bool _isLoading = false;
  bool _isOffline = false;
  String? _errorMessage;
  List<ServiceSummary> _services = [];
  List<WeatherAlert> _weatherAlerts = [];
  bool _flushing = false;

  AppState({required this.storage, ApiService? apiOverride}) {
    _zip = storage.savedZip;
    _state = storage.savedState;
    api = apiOverride ??
        ApiService(
          baseUrl: storage.baseUrl,
          deviceId: storage.deviceId,
        );
    loadServices();
    loadConfig();
  }

  String get selectedCategory => _selectedCategory;
  String get searchQuery => _searchQuery;
  String? get zip => _zip;
  String? get state => _state;
  bool get isLoading => _isLoading;
  bool get isOffline => _isOffline;
  DateTime? get lastCachedTime => storage.lastCachedTime;
  String? get errorMessage => _errorMessage;
  List<WeatherAlert> get weatherAlerts => _weatherAlerts;
  int get pendingReportCount => storage.pendingReports.length;

  List<ServiceSummary> get services {
    var filtered = _services;
    if (_searchQuery.isNotEmpty) {
      final q = _searchQuery.toLowerCase();
      filtered = filtered
          .where((s) => s.name.toLowerCase().contains(q) || s.slug.toLowerCase().contains(q))
          .toList();
    }
    return filtered;
  }

  List<ServiceSummary> get outageServices =>
      services.where((s) => s.level != StatusLevel.ok).toList();

  List<ServiceSummary> get favoriteServices =>
      services.where((s) => storage.isFavorite(s.slug)).toList();

  void setCategory(String category) {
    if (_selectedCategory == category) return;
    _selectedCategory = category;
    notifyListeners();
    loadServices();
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    notifyListeners();
  }

  Future<void> setZip(String? newZip) async {
    _zip = newZip;
    await storage.setSavedZip(newZip);
    notifyListeners();
    loadServices();
  }

  Future<void> setStateCode(String? newState) async {
    _state = newState;
    await storage.setSavedState(newState);
    notifyListeners();
    loadServices();
  }

  Future<void> clearLocation() async {
    _zip = null;
    _state = null;
    await storage.setSavedZip(null);
    await storage.setSavedState(null);
    notifyListeners();
    loadServices();
  }

  Future<void> toggleFavorite(String slug) async {
    await storage.toggleFavorite(slug);
    notifyListeners();
  }

  bool isFavorite(String slug) => storage.isFavorite(slug);

  List<WatchlistLocation> get watchlist => storage.watchlist;

  Future<void> saveWatchlistLocation(WatchlistLocation location) async {
    await storage.saveWatchlistLocation(location);
    notifyListeners();
  }

  Future<void> deleteWatchlistLocation(String id) async {
    await storage.deleteWatchlistLocation(id);
    notifyListeners();
  }

  ({String url, String attribution})? _serverTiles;

  /// The user's own provider if they chose one, else the server's, else Esri.
  String get mapTileUrl => storage.userTiles?.url ?? _serverTiles?.url ?? StorageService.esriUrl;
  String get mapAttribution => storage.userTiles?.attribution ?? _serverTiles?.attribution ?? StorageService.esriAttribution;

  Future<void> loadConfig() async {
    try {
      _serverTiles = await api.getMapTiles();
      notifyListeners();
    } on ApiException {
      // Keep the previous or fallback tiles.
    }
  }

  Future<void> updateMapSettings(String provider, String apiKey) async {
    await storage.setMapProvider(provider);
    await storage.setMapApiKey(apiKey);
    notifyListeners();
  }

  void updateBaseUrl(String newUrl) {
    storage.setBaseUrl(newUrl);
    api = ApiService(baseUrl: newUrl, deviceId: storage.deviceId);
    loadServices();
    loadConfig();
  }

  Future<void> loadServices() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final results = await Future.wait([
        api.getServices(
          category: _selectedCategory,
          zip: _zip,
          state: _state,
        ),
        api.getWeatherAlerts(
          zip: _zip,
          state: _state,
        ),
      ]);
      _services = results[0] as List<ServiceSummary>;
      _weatherAlerts = results[1] as List<WeatherAlert>;
      _isOffline = false;
      await storage.cacheServices(_services);
      // We're online: send anything queued while we weren't.
      await flushPendingReports();
    } on ApiException catch (e) {
      // Never substitute invented data. Show the last real status, labeled as
      // offline, or say plainly that status couldn't be loaded.
      final cached = storage.getCachedServices();
      if (cached != null && cached.isNotEmpty) {
        _services = cached;
        _isOffline = true;
      } else {
        _services = [];
        _isOffline = false;
        _errorMessage = e.message;
      }
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Submit a report, queueing it on the phone if the server can't be reached.
  Future<ReportResult> submitReport({
    required String serviceSlug,
    required String problemType,
    required String zip,
    String comment = '',
  }) async {
    final result = await api.submitReport(
      serviceSlug: serviceSlug,
      problemType: problemType,
      zip: zip,
      comment: comment,
    );
    if (result.outcome == ReportOutcome.offline) {
      await storage.addPendingReport(PendingReport(
        serviceSlug: serviceSlug,
        problemType: problemType,
        zip: zip,
        comment: comment,
        createdAt: DateTime.now(),
      ));
      notifyListeners();
    }
    return result;
  }

  /// Send queued reports. Reports the server rejects, or that are too old to
  /// describe a current outage, are dropped; ones that still can't reach the
  /// server stay queued.
  Future<int> flushPendingReports() async {
    if (_flushing) return 0;
    final queue = storage.pendingReports;
    if (queue.isEmpty) return 0;
    _flushing = true;
    var sent = 0;
    final keep = <PendingReport>[];
    try {
      final now = DateTime.now();
      for (final r in queue) {
        if (r.isStale(now)) continue;
        final result = await api.submitReport(
          serviceSlug: r.serviceSlug,
          problemType: r.problemType,
          zip: r.zip,
          comment: r.comment,
        );
        if (result.outcome == ReportOutcome.sent) sent++;
        if (result.outcome == ReportOutcome.offline) keep.add(r);
      }
      await storage.setPendingReports(keep);
    } finally {
      _flushing = false;
    }
    return sent;
  }
}
