import 'package:intl/intl.dart';
import '../models/credit_claim_model.dart';

class CreditService {
  /// Prorated cost of the time without service: monthly bill ÷ 720 hours
  /// (a 30-day month) × hours out. Providers set their own credit policies;
  /// this is what the lost time cost, not a promise of what they'll pay.
  double calculateProratedCredit({
    required double monthlyBill,
    required int durationMinutes,
  }) {
    if (monthlyBill <= 0 || durationMinutes <= 0) return 0;
    return monthlyBill / 720.0 * (durationMinutes / 60.0);
  }

  /// A credit request the user sends themselves. It states only what's true:
  /// the times the user confirms, and Rollercoaster's record only when the
  /// outage came from Rollercoaster's own history.
  String generateClaimLetter({
    required OutageIncidentRecord incident,
    required String customerName,
    required String accountNumber,
    required double monthlyBill,
  }) {
    final fmt = DateFormat('MMMM d, yyyy h:mm a');
    final startStr = fmt.format(incident.startedAt);
    final endStr = incident.resolvedAt != null ? fmt.format(incident.resolvedAt!) : 'the time of writing';
    final prorated = calculateProratedCredit(
      monthlyBill: monthlyBill,
      durationMinutes: incident.durationMinutes,
    );

    final account = accountNumber.trim().isEmpty ? '[ACCOUNT NUMBER]' : accountNumber.trim();
    final name = customerName.trim().isEmpty ? '[YOUR NAME]' : customerName.trim();
    final zipLine = incident.zip.isEmpty ? '' : ' (service ZIP ${incident.zip})';

    final evidence = incident.isRecorded
        ? '\nRollercoaster, an independent outage tracker, also recorded '
            '${incident.peakLevel == 'problems' ? 'an outage' : 'reported problems'} with ${incident.serviceName}'
            '${incident.areaLabel.isEmpty ? '' : ' in ${incident.areaLabel}'} during this period.\n'
        : '';

    return '''
Hello,

I'm writing about my ${incident.serviceName} service, account $account$zipLine.

My service was unavailable from $startStr to $endStr, about ${incident.formattedDuration}.
$evidence
I'd like to request a credit on my bill for the time the service was unavailable. Based on my monthly bill of \$${monthlyBill.toStringAsFixed(2)}, the prorated cost of this outage is about \$${prorated.toStringAsFixed(2)}.

Please apply the credit to my account and let me know when it's done.

Thank you,
$name
''';
  }
}
