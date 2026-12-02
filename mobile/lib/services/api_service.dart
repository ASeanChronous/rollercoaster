import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/credit_claim_model.dart';
import '../models/service_model.dart';
import '../models/map_models.dart';
import '../models/weather_alert_model.dart';

/// Thrown when the Rollercoaster server can't be reached or returns an error.
///
/// Callers must show this honestly (cached data labeled as offline, or an
/// error). There is deliberately no sample-data fallback: showing invented
/// outages as live misleads users.
class ApiException implements Exception {
  final String message;

  /// True when the server was never reached (no connection, DNS, timeout).
  final bool isNetworkError;

  ApiException(this.message, {this.isNetworkError = false});

  @override
  String toString() => message;
}

/// Outcome of submitting a crowd report.
enum ReportOutcome { sent, rejected, offline }

class ReportResult {
  final ReportOutcome outcome;
  final String? id;

  /// Reports near the user in the last hour, including this one.
  final int? nearbyLastHour;
  final String? error;

  const ReportResult._(this.outcome, {this.id, this.nearbyLastHour, this.error});

  factory ReportResult.sent(String? id, int? nearby) => ReportResult._(ReportOutcome.sent, id: id, nearbyLastHour: nearby);
  factory ReportResult.rejected(String error) => ReportResult._(ReportOutcome.rejected, error: error);
  factory ReportResult.offline() => const ReportResult._(ReportOutcome.offline);
}

class ApiService {
  final String baseUrl;
  final String deviceId;
  final http.Client _client;

  ApiService({required this.baseUrl, required this.deviceId, http.Client? client})
      : _client = client ?? http.Client();

  Uri _uri(String path, [Map<String, dynamic>? queryParameters]) {
    final cleanBase = baseUrl.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$cleanBase$path');
    if (queryParameters != null && queryParameters.isNotEmpty) {
      return uri.replace(
        queryParameters: queryParameters.map(
          (k, v) => MapEntry(k, v?.toString() ?? ''),
        )..removeWhere((k, v) => v.isEmpty),
      );
    }
    return uri;
  }

  Map<String, dynamic> _scope({String? zip, String? state}) => {
        if (zip != null && zip.isNotEmpty) 'zip': zip,
        if (state != null && state.isNotEmpty) 'state': state,
      };

  /// GET a JSON object, or throw [ApiException].
  Future<Map<String, dynamic>> _getJson(
    String path, [
    Map<String, dynamic>? query,
    Duration timeout = const Duration(seconds: 6),
  ]) async {
    final http.Response response;
    try {
      response = await _client.get(_uri(path, query)).timeout(timeout);
    } on TimeoutException {
      throw ApiException('Rollercoaster took too long to respond.', isNetworkError: true);
    } on Exception {
      // http.ClientException (which wraps socket errors), TLS failures, etc.
      throw ApiException("Can't reach Rollercoaster. Check your connection.", isNetworkError: true);
    }
    Map<String, dynamic>? body;
    try {
      body = json.decode(response.body) as Map<String, dynamic>;
    } catch (_) {
      body = null;
    }
    if (response.statusCode != 200 || body == null) {
      throw ApiException(body?['error']?.toString() ?? 'Rollercoaster returned an error (${response.statusCode}).');
    }
    return body;
  }

  Future<List<ServiceSummary>> getServices({
    String? category,
    String? zip,
    String? state,
  }) async {
    final data = await _getJson('/api/services', {
      if (category != null && category != 'all') 'category': category,
      ..._scope(zip: zip, state: state),
    });
    final list = data['services'] as List<dynamic>? ?? [];
    return list.map((item) => ServiceSummary.fromJson(item as Map<String, dynamic>)).toList();
  }

  Future<ServiceDetail> getServiceDetail(
    String slug, {
    String? zip,
    String? state,
  }) async {
    final data = await _getJson('/api/services/$slug', _scope(zip: zip, state: state));
    return ServiceDetail.fromJson(data);
  }

  /// Submit a crowd report. Never pretends to succeed: an unreachable server
  /// returns [ReportOutcome.offline] so the caller can queue the report.
  Future<ReportResult> submitReport({
    required String serviceSlug,
    required String problemType,
    required String zip,
    String? comment,
  }) async {
    final http.Response response;
    try {
      response = await _client
          .post(
            _uri('/api/reports'),
            headers: {'Content-Type': 'application/json'},
            body: json.encode({
              'service': serviceSlug,
              'problemType': problemType,
              'zip': zip,
              'comment': comment ?? '',
              'deviceId': deviceId,
            }),
          )
          .timeout(const Duration(seconds: 8));
    } on Exception {
      // Timeout, no connection, TLS failure: the report never reached us.
      return ReportResult.offline();
    }

    Map<String, dynamic> data;
    try {
      data = json.decode(response.body) as Map<String, dynamic>;
    } catch (_) {
      data = {};
    }
    if (response.statusCode == 200 || response.statusCode == 201) {
      return ReportResult.sent(data['id']?.toString(), (data['nearbyLastHour'] as num?)?.toInt());
    }
    return ReportResult.rejected(data['error']?.toString() ?? 'Your report was not accepted (${response.statusCode}).');
  }

  Future<Map<String, dynamic>?> lookupZip(String zip) async {
    try {
      return await _getJson('/api/geo', {'zip': zip});
    } on ApiException {
      return null;
    }
  }

  /// Severe-weather warnings for a ZIP or state. Weather is context only, so a
  /// failure returns an empty list rather than blocking the page. Nothing is
  /// ever invented here.
  Future<List<WeatherAlert>> getWeatherAlerts({String? zip, String? state}) async {
    final query = _scope(zip: zip, state: state);
    if (query.isEmpty) return [];
    try {
      final data = await _getJson('/api/weather', query);
      final list = data['alerts'] as List<dynamic>? ?? [];
      return list.map((item) => WeatherAlert.fromJson(item as Map<String, dynamic>)).toList();
    } on ApiException {
      return [];
    }
  }

  Future<({List<MapCell> cells, List<StateOutageSummary> states})> getMapData({
    int minutes = 60,
    String? category,
    String? serviceSlug,
  }) async {
    final data = await _getJson('/api/map', {
      'minutes': minutes,
      if (category != null && category != 'all') 'category': category,
      if (serviceSlug != null && serviceSlug.isNotEmpty) 'service': serviceSlug,
    });
    final rawCells = data['cells'] as List<dynamic>? ?? [];
    final rawStates = data['states'] as List<dynamic>? ?? [];
    return (
      cells: rawCells.map((c) => MapCell.fromJson(c as Map<String, dynamic>)).toList(),
      states: rawStates.map((s) => StateOutageSummary.fromJson(s as Map<String, dynamic>)).toList(),
    );
  }

  /// Runtime settings from the server, e.g. which map tile provider to use.
  Future<({String url, String attribution})?> getMapTiles() async {
    final data = await _getJson('/api/config');
    final tiles = data['tiles'] as Map<String, dynamic>?;
    final url = tiles?['url'] as String?;
    if (url == null || url.isEmpty) return null;
    return (url: url, attribution: plainAttribution(tiles?['attribution'] as String? ?? ''));
  }

  /// The server sends HTML attribution for the web map; the app shows plain text.
  static String plainAttribution(String html) => html
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll('&copy;', '©')
      .replaceAll('&amp;', '&')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// Outages Rollercoaster recorded for home-service providers in a ZIP's
  /// state (and nationwide) over the server's history window. Used by the
  /// bill credit claimer.
  Future<List<OutageIncidentRecord>> getOutageHistory({String? zip, String? state}) async {
    final data = await _getJson('/api/history', _scope(zip: zip, state: state));
    final list = data['incidents'] as List<dynamic>? ?? [];
    return list
        .map((item) => OutageIncidentRecord.fromHistoryJson(item as Map<String, dynamic>, zip: zip ?? ''))
        .toList();
  }
}
