// Guards against the launch blockers in docs/PRD.md §8: the app must never
// show invented outages, claim an unsent report was sent, or build credit
// requests from outages that didn't happen.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:rollercoaster_mobile/constants/app_constants.dart';
import 'package:rollercoaster_mobile/main.dart';
import 'package:rollercoaster_mobile/models/credit_claim_model.dart';
import 'package:rollercoaster_mobile/models/diagnostics_model.dart';
import 'package:rollercoaster_mobile/models/watchlist_model.dart';
import 'package:rollercoaster_mobile/providers/app_state.dart';
import 'package:rollercoaster_mobile/services/api_service.dart';
import 'package:rollercoaster_mobile/services/credit_service.dart';
import 'package:rollercoaster_mobile/services/diagnostics_service.dart';
import 'package:rollercoaster_mobile/services/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

ApiService apiWith(MockClientHandler handler) =>
    ApiService(baseUrl: 'https://example.test', deviceId: 'test-device', client: MockClient(handler));

final offline = apiWith((_) async => throw http.ClientException('no route to host'));

const serviceJson = {
  'slug': 'spectrum',
  'name': 'Spectrum',
  'category': 'isp',
  'status': {'level': 'ok', 'confidence': 0.8, 'current': 1, 'baseline': 2, 'ratio': 0.5, 'reasons': [], 'sourcesReporting': [], 'sourcesTotal': 2},
  'spark': [],
};

Future<StorageService> freshStorage([Map<String, Object> values = const {}]) async {
  SharedPreferences.setMockInitialValues(values);
  final storage = StorageService();
  await storage.init();
  return storage;
}

void main() {
  group('ApiService never invents data', () {
    test('throws when the server is unreachable instead of returning samples', () async {
      expect(() => offline.getServices(), throwsA(isA<ApiException>().having((e) => e.isNetworkError, 'network', true)));
      expect(() => offline.getServiceDetail('spectrum'), throwsA(isA<ApiException>()));
      expect(() => offline.getMapData(), throwsA(isA<ApiException>()));
    });

    test('throws on a server error and passes its message through', () async {
      final api = apiWith((_) async => http.Response(jsonEncode({'error': 'Enter a valid US ZIP code.'}), 400));
      expect(() => api.getServices(zip: '00000'), throwsA(isA<ApiException>().having((e) => e.message, 'message', 'Enter a valid US ZIP code.')));
    });

    test('returns no weather alerts on failure, never made-up warnings', () async {
      expect(await offline.getWeatherAlerts(zip: '75201'), isEmpty);
      expect(await offline.getWeatherAlerts(), isEmpty);
    });

    test('parses live services', () async {
      final api = apiWith((req) async {
        expect(req.url.path, '/api/services');
        expect(req.url.queryParameters['zip'], '75201');
        return http.Response(jsonEncode({'services': [serviceJson]}), 200);
      });
      final list = await api.getServices(zip: '75201');
      expect(list.single.slug, 'spectrum');
    });
  });

  group('Reports are never falsely confirmed', () {
    test('an unreachable server is reported as offline, not sent', () async {
      final r = await offline.submitReport(serviceSlug: 'spectrum', problemType: 'slow', zip: '75201');
      expect(r.outcome, ReportOutcome.offline);
      expect(r.nearbyLastHour, isNull);
    });

    test('a rejected report carries the server reason', () async {
      final api = apiWith((_) async => http.Response(jsonEncode({'error': 'You already reported this service recently.'}), 429));
      final r = await api.submitReport(serviceSlug: 'spectrum', problemType: 'slow', zip: '75201');
      expect(r.outcome, ReportOutcome.rejected);
      expect(r.error, contains('already reported'));
    });

    test('a sent report returns the real nearby count', () async {
      final api = apiWith((_) async => http.Response(jsonEncode({'ok': true, 'id': 'abc', 'nearbyLastHour': 4}), 201));
      final r = await api.submitReport(serviceSlug: 'spectrum', problemType: 'slow', zip: '75201');
      expect(r.outcome, ReportOutcome.sent);
      expect(r.nearbyLastHour, 4);
    });

    test('offline reports are queued, then sent when back online', () async {
      final storage = await freshStorage();
      final state = AppState(storage: storage, apiOverride: offline);
      await state.loadServices();
      final r = await state.submitReport(serviceSlug: 'spectrum', problemType: 'slow', zip: '75201');
      expect(r.outcome, ReportOutcome.offline);
      expect(state.pendingReportCount, 1);

      var posted = 0;
      state.api = apiWith((req) async {
        if (req.method == 'POST') {
          posted++;
          return http.Response(jsonEncode({'id': 'x', 'nearbyLastHour': 2}), 201);
        }
        if (req.url.path == '/api/services') return http.Response(jsonEncode({'services': [serviceJson]}), 200);
        return http.Response(jsonEncode({'alerts': []}), 200);
      });
      await state.loadServices();
      expect(posted, 1);
      expect(state.pendingReportCount, 0);
    });

    test('queued reports older than two hours are dropped, not sent', () async {
      final storage = await freshStorage();
      await storage.addPendingReport(PendingReport(
        serviceSlug: 'spectrum',
        problemType: 'slow',
        zip: '75201',
        comment: '',
        createdAt: DateTime.now().subtract(const Duration(hours: 3)),
      ));
      var posted = 0;
      final state = AppState(storage: storage, apiOverride: apiWith((req) async {
        if (req.method == 'POST') posted++;
        return http.Response(jsonEncode({'services': [], 'alerts': []}), 200);
      }));
      await state.loadServices();
      expect(posted, 0);
      expect(state.pendingReportCount, 0);
    });
  });

  group('Offline mode shows only real cached data', () {
    test('discards caches written by older builds that may hold sample outages', () async {
      final storage = await freshStorage({
        'cached_services_data': jsonEncode([serviceJson]),
        'cached_services_timestamp': 1,
      });
      expect(storage.getCachedServices(), isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('cached_services_data'), isFalse);
    });

    test('with no cache, an outage leaves an error and no services', () async {
      final state = AppState(storage: await freshStorage(), apiOverride: offline);
      await state.loadServices();
      expect(state.services, isEmpty);
      expect(state.isOffline, isFalse);
      expect(state.errorMessage, isNotNull);
    });

    test('with a real cache, it is shown and labeled offline', () async {
      final storage = await freshStorage();
      await storage.cacheServices([await apiWith((_) async => http.Response(jsonEncode({'services': [serviceJson]}), 200)).getServices().then((l) => l.single)]);
      final state = AppState(storage: storage, apiOverride: offline);
      await state.loadServices();
      expect(state.isOffline, isTrue);
      expect(state.services.single.slug, 'spectrum');
    });

    testWidgets('home says status is unavailable instead of showing an all-clear', (tester) async {
      final storage = await freshStorage();
      await tester.pumpWidget(MultiProvider(
        providers: [ChangeNotifierProvider(create: (_) => AppState(storage: storage, apiOverride: offline))],
        child: const RollercoasterApp(),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Status unavailable'), findsWidgets);
      expect(find.text('Spectrum'), findsNothing);
    });
  });

  group('Watchlist', () {
    test('starts empty instead of with made-up places', () async {
      expect((await freshStorage()).watchlist, isEmpty);
    });

    test('maps provider IDs saved by older versions to the server\'s IDs', () {
      final loc = WatchlistLocation.fromJson({'id': 'a', 'label': 'Home', 'zip': '10001', 'primaryIspSlug': 'verizon'});
      expect(loc.primaryIspSlug, 'verizon-fios');
    });
  });

  group('Credit requests state only what is true', () {
    final service = CreditService();
    final start = DateTime(2026, 11, 30, 14);

    test('prorates the bill over a 30-day month', () {
      expect(service.calculateProratedCredit(monthlyBill: 72, durationMinutes: 600), closeTo(1.0, 1e-9));
      expect(service.calculateProratedCredit(monthlyBill: 72, durationMinutes: 0), 0);
    });

    test('a user-entered outage does not cite Rollercoaster or claim verification', () {
      final letter = service.generateClaimLetter(
        incident: OutageIncidentRecord(id: 'm', serviceName: 'Spectrum', serviceSlug: 'spectrum', zip: '75201', startedAt: start, resolvedAt: start.add(const Duration(hours: 3))),
        customerName: 'Alex',
        accountNumber: '123',
        monthlyBill: 90,
      );
      expect(letter, contains('about 3h'));
      expect(letter, isNot(contains('Rollercoaster')));
      for (final word in ['verified', 'confirmed', 'guarantee']) {
        expect(letter.toLowerCase(), isNot(contains(word)));
      }
    });

    test('a recorded outage cites Rollercoaster and its area', () {
      final rec = OutageIncidentRecord.fromHistoryJson({
        'slug': 'xfinity', 'name': 'Xfinity (Comcast)', 'area': 'IL', 'areaName': 'Illinois',
        'start': start.millisecondsSinceEpoch, 'end': start.add(const Duration(hours: 2)).millisecondsSinceEpoch, 'peak': 'problems',
      }, zip: '60601');
      expect(rec.isRecorded, isTrue);
      expect(rec.durationMinutes, 120);
      final letter = service.generateClaimLetter(incident: rec, customerName: '', accountNumber: '', monthlyBill: 60);
      expect(letter, contains('Rollercoaster, an independent outage tracker, also recorded an outage with Xfinity (Comcast) in Illinois'));
    });
  });

  group('Diagnoser', () {
    test("doesn't guess whose fault it is when outage data is unavailable", () {
      final v = DiagnosticsService.verdictFor(targetName: 'Spectrum', generalInternetOk: false, latency: 0, serviceDetail: null, nearbyServices: null);
      expect(v.type, DiagnosticVerdictType.cannotCheck);
    });
  });

  group('Map tiles', () {
    test("use the server's provider by default, and the user's own choice when set", () async {
      final storage = await freshStorage();
      final state = AppState(storage: storage, apiOverride: apiWith((req) async {
        if (req.url.path == '/api/config') {
          return http.Response(jsonEncode({'tiles': {'url': 'https://tiles.example/{z}/{x}/{y}.png', 'attribution': '&copy; <a href="https://x">Example</a> &amp; friends'}}), 200);
        }
        return http.Response(jsonEncode({'services': [], 'alerts': []}), 200);
      }));
      await state.loadConfig();
      expect(state.mapTileUrl, 'https://tiles.example/{z}/{x}/{y}.png');
      expect(state.mapAttribution, '© Example & friends');

      await state.updateMapSettings('osm', '');
      expect(state.mapTileUrl, 'https://tile.openstreetmap.org/{z}/{x}/{y}.png');
      expect(state.mapAttribution, contains('OpenStreetMap'));
    });

    test('fall back to Esri, with attribution, when the server is unreachable', () async {
      final state = AppState(storage: await freshStorage(), apiOverride: offline);
      await state.loadConfig();
      expect(state.mapTileUrl, StorageService.esriUrl);
      expect(state.mapAttribution, isNotEmpty);
    });
  });

  group('Service catalog', () {
    test('matches the server registry, so offline reports use valid IDs', () {
      final ts = File('../src/lib/services.ts').readAsStringSync();
      final server = {
        for (final m in RegExp(r'slug: "([a-z0-9-]+)", name: "([^"]+)", category: "(\w+)"').allMatches(ts)) m[1]!: (m[2]!, m[3]!),
      };
      expect(server.length, greaterThan(40));
      expect(AppConstants.serviceCatalog, server);
    });
  });

  group('Report problem types', () {
    test('match what the server accepts for each category', () {
      // The server rejects any other combination, so keep the two in step.
      final ts = File('../src/lib/services.ts').readAsStringSync();
      final server = <String, List<String>>{};
      final consts = {for (final m in RegExp(r'const (\w+)_PROBLEMS: ProblemType\[\] = \[([^\]]*)\]').allMatches(ts)) m[1]!: m[2]!};
      List<String> parse(String list) => RegExp(r'"(\w+)"').allMatches(list).map((m) => m[1]!).toList();
      final defaults = ts.substring(ts.indexOf('const DEFAULTS'), ts.indexOf('};', ts.indexOf('const DEFAULTS')));
      for (final m in RegExp(r'(\w+): \{ problemTypes: (\w+_PROBLEMS|\[[^\]]*\])').allMatches(defaults)) {
        final v = m[2]!;
        server[m[1]!] = v.startsWith('[') ? parse(v) : parse(consts[v.replaceAll('_PROBLEMS', '')]!);
      }
      expect(server.keys.toSet(), AppConstants.problemTypesByCategory.keys.toSet());
      server.forEach((cat, types) => expect(AppConstants.problemTypesByCategory[cat], types, reason: cat));
    });
  });
}
