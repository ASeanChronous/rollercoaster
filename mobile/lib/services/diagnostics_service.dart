import 'dart:async';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../models/diagnostics_model.dart';
import '../models/service_model.dart';
import 'api_service.dart';

class DiagnosticsService {
  final ApiService api;
  final http.Client _client;

  DiagnosticsService({required this.api, http.Client? client}) : _client = client ?? http.Client();

  Future<DiagnosticVerdict> runDiagnostics({
    required ServiceSummary targetService,
    required String? zip,
    required String? state,
    required void Function(int stepIndex, DiagnosticStep updatedStep) onStepUpdate,
  }) async {
    // Step 0: Check Local & Backbone Connectivity
    onStepUpdate(0, DiagnosticStep(
      title: 'Testing General Internet Access',
      description: 'Pinging global edge CDN...',
      isRunning: true,
    ));

    bool generalInternetOk = false;
    int latency = 0;

    for (final probe in [
      'https://1.1.1.1/cdn-cgi/trace',
      'https://dns.google/resolve?name=cloudflare.com',
    ]) {
      final stopwatch = Stopwatch()..start();
      try {
        final res = await _client.get(Uri.parse(probe)).timeout(const Duration(seconds: 4));
        if (res.statusCode == 200) {
          generalInternetOk = true;
          latency = stopwatch.elapsedMilliseconds;
          break;
        }
      } catch (_) {
        // Try the next probe.
      }
    }

    onStepUpdate(0, DiagnosticStep(
      title: 'General Internet Access',
      description: generalInternetOk
          ? 'Connected to global internet ($latency ms)'
          : 'Could not reach the global internet',
      isSuccess: generalInternetOk,
      isRunning: false,
      latencyMs: latency > 0 ? latency : null,
    ));

    await Future.delayed(const Duration(milliseconds: 400));

    // Step 1: Check Target Service Status in Rollercoaster Engine
    onStepUpdate(1, DiagnosticStep(
      title: 'Checking ${targetService.name} Status',
      description: 'Querying crowd and provider feeds...',
      isRunning: true,
    ));

    ServiceDetail? serviceDetail;
    try {
      serviceDetail = await api.getServiceDetail(targetService.slug, zip: zip, state: state);
    } on ApiException {
      serviceDetail = null;
    }

    final isServiceDown = serviceDetail != null && serviceDetail.status.level != StatusLevel.ok;

    onStepUpdate(1, DiagnosticStep(
      title: '${targetService.name} Status',
      description: serviceDetail == null
          ? "Couldn't reach Rollercoaster to check ${targetService.name}"
          : isServiceDown
              ? '${targetService.name} has ${serviceDetail.status.current} reports (${serviceDetail.status.ratio.toStringAsFixed(1)}x normal)'
              : '${targetService.name} is running normally (${serviceDetail.uptime24h.toStringAsFixed(1)}% normal in 24 hr)',
      isSuccess: serviceDetail == null ? false : !isServiceDown,
      isRunning: false,
    ));

    await Future.delayed(const Duration(milliseconds: 400));

    // Step 2: Check Local ISP & Neighborhood Status
    onStepUpdate(2, DiagnosticStep(
      title: 'Analyzing Local ISP & Neighborhood',
      description: 'Scanning reports within 15 miles...',
      isRunning: true,
    ));

    List<ServiceSummary>? nearbyServices;
    try {
      nearbyServices = await api.getServices(category: 'isp', zip: zip, state: state);
    } on ApiException {
      nearbyServices = null;
    }
    final affectedIsps = (nearbyServices ?? []).where((s) => s.level != StatusLevel.ok).toList();
    final isIspDown = affectedIsps.isNotEmpty;

    onStepUpdate(2, DiagnosticStep(
      title: 'Neighborhood & ISP Network',
      description: nearbyServices == null
          ? "Couldn't check providers near you"
          : isIspDown
              ? '${affectedIsps.first.name} has reported problems in your area'
              : 'Local internet providers are operating normally',
      isSuccess: nearbyServices == null ? false : !isIspDown,
      isRunning: false,
    ));

    await Future.delayed(const Duration(milliseconds: 300));

    return verdictFor(
      targetName: targetService.name,
      generalInternetOk: generalInternetOk,
      latency: latency,
      serviceDetail: serviceDetail,
      nearbyServices: nearbyServices,
    );
  }

  /// Step 3: the verdict. Kept separate so it can be tested without network.
  static DiagnosticVerdict verdictFor({
    required String targetName,
    required bool generalInternetOk,
    required int latency,
    required ServiceDetail? serviceDetail,
    required List<ServiceSummary>? nearbyServices,
  }) {
    // Without outage data we can't say whose fault it is, so don't guess.
    if (serviceDetail == null || nearbyServices == null) {
      return DiagnosticVerdict(
        type: DiagnosticVerdictType.cannotCheck,
        headline: "Can't Check Right Now",
        summary: generalInternetOk
            ? "Your internet works ($latency ms), but Rollercoaster couldn't be reached to check for outages."
            : "This phone can't reach the internet, so Rollercoaster can't check for outages near you.",
        recommendedAction: generalInternetOk
            ? 'Try again in a minute. Meanwhile, restarting the app or signing out and back in often fixes app-level problems.'
            : 'Switch between Wi-Fi and cellular data to see which one is down. The Offline Emergency Guide has steps that work with no connection.',
        color: const Color(0xFF94A3B8), // Slate
        icon: Icons.help_outline_rounded,
      );
    }

    final isServiceDown = serviceDetail.status.level != StatusLevel.ok;
    final affectedIsps = nearbyServices.where((s) => s.level != StatusLevel.ok).toList();

    if (isServiceDown && generalInternetOk) {
      return DiagnosticVerdict(
        type: DiagnosticVerdictType.itsThem,
        headline: "It's Them!",
        summary: "Your internet is working ($latency ms), but $targetName has reported problems right now.",
        recommendedAction:
            "Restarting your router probably won't help. The problem is most likely on $targetName's side. Turn on alerts to hear when it's fixed.",
        color: const Color(0xFFEF4444), // Red
        icon: Icons.cloud_off_rounded,
      );
    } else if (!generalInternetOk && affectedIsps.isNotEmpty) {
      final isp = affectedIsps.first;
      return DiagnosticVerdict(
        type: DiagnosticVerdictType.itsYourIsp,
        headline: "It's Your ISP (${isp.name})",
        summary:
            "Your internet connection failed, and ${isp.name} has ${isp.current} reports in your area right now (${isp.ratio.toStringAsFixed(1)}x normal volume).",
        recommendedAction:
            "This looks like a provider outage near you. Switch your phone to cellular data or Personal Hotspot until it's fixed.",
        color: const Color(0xFFF97316), // Orange
        icon: Icons.wifi_off_rounded,
      );
    } else if (!generalInternetOk) {
      return DiagnosticVerdict(
        type: DiagnosticVerdictType.localGlitch,
        headline: "Local Wi-Fi or Device Glitch",
        summary: "Your device cannot reach the internet, but no widespread ISP outages are reported in your area.",
        recommendedAction:
            "Try toggling Airplane Mode, restarting your phone's Wi-Fi, or power-cycling your home router for 60 seconds.",
        color: const Color(0xFFF59E0B), // Amber
        icon: Icons.router_rounded,
      );
    }
    return DiagnosticVerdict(
      type: DiagnosticVerdictType.allOperational,
      headline: "Everything Looks Operational!",
      summary:
          "Your internet connection works ($latency ms), and $targetName is operating normally with no widespread disruptions.",
      recommendedAction:
          "If you are having trouble logging in, try clearing your browser cache, checking your account credentials, or restarting the app.",
      color: const Color(0xFF10B981), // Emerald Green
      icon: Icons.verified_rounded,
    );
  }
}
