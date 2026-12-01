/// Where an outage record came from. The claim letter only cites
/// Rollercoaster as a source for outages it actually recorded.
enum IncidentSource { recorded, userEntered }

class OutageIncidentRecord {
  final String id;
  final String serviceName;
  final String serviceSlug;
  final String zip;
  final DateTime startedAt;
  final DateTime? resolvedAt;

  /// Where Rollercoaster saw the outage, e.g. "Texas" or "Nationwide".
  final String areaLabel;

  /// Worst status Rollercoaster recorded: "possible" or "problems".
  final String? peakLevel;
  final IncidentSource source;

  OutageIncidentRecord({
    required this.id,
    required this.serviceName,
    required this.serviceSlug,
    required this.zip,
    required this.startedAt,
    this.resolvedAt,
    this.areaLabel = '',
    this.peakLevel,
    this.source = IncidentSource.userEntered,
  });

  bool get isResolved => resolvedAt != null;
  bool get isRecorded => source == IncidentSource.recorded;

  int get durationMinutes {
    final end = resolvedAt ?? DateTime.now();
    final minutes = end.difference(startedAt).inMinutes;
    return minutes < 0 ? 0 : minutes;
  }

  String get formattedDuration {
    final hours = durationMinutes ~/ 60;
    final mins = durationMinutes % 60;
    if (hours > 0 && mins > 0) return '${hours}h ${mins}m';
    if (hours > 0) return '${hours}h';
    return '${mins}m';
  }

  OutageIncidentRecord copyWith({DateTime? startedAt, DateTime? resolvedAt, String? zip}) {
    return OutageIncidentRecord(
      id: id,
      serviceName: serviceName,
      serviceSlug: serviceSlug,
      zip: zip ?? this.zip,
      startedAt: startedAt ?? this.startedAt,
      resolvedAt: resolvedAt ?? this.resolvedAt,
      areaLabel: areaLabel,
      peakLevel: peakLevel,
      source: source,
    );
  }

  /// Parses one entry from the server's `/api/history` response.
  factory OutageIncidentRecord.fromHistoryJson(Map<String, dynamic> json, {required String zip}) {
    final start = (json['start'] as num).toInt();
    final end = (json['end'] as num?)?.toInt();
    return OutageIncidentRecord(
      id: '${json['slug']}-${json['area']}-$start',
      serviceName: json['name'] as String? ?? json['slug'] as String? ?? '',
      serviceSlug: json['slug'] as String? ?? '',
      zip: zip,
      startedAt: DateTime.fromMillisecondsSinceEpoch(start),
      resolvedAt: end != null ? DateTime.fromMillisecondsSinceEpoch(end) : null,
      areaLabel: json['areaName'] as String? ?? json['area'] as String? ?? '',
      peakLevel: json['peak'] as String?,
      source: IncidentSource.recorded,
    );
  }
}
