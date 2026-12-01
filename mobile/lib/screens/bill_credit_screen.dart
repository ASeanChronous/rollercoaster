import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../constants/app_constants.dart';
import '../models/credit_claim_model.dart';
import '../providers/app_state.dart';
import '../services/api_service.dart';
import '../services/credit_service.dart';

class BillCreditScreen extends StatefulWidget {
  const BillCreditScreen({super.key});

  @override
  State<BillCreditScreen> createState() => _BillCreditScreenState();
}

class _BillCreditScreenState extends State<BillCreditScreen> {
  static const _manualId = '__manual__';
  static const _panel = Color(0xFF1E293B);
  static const _edge = Color(0xFF334155);
  static const _accent = Color(0xFF38BDF8);

  final CreditService _creditService = CreditService();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _accountController = TextEditingController();

  List<OutageIncidentRecord> _recorded = [];
  bool _loading = true;
  String? _loadError;

  /// The recorded incident picked, or [_manualId] for one the user enters.
  String? _choice;
  String _manualProvider = AppConstants.billedProviders.keys.first;
  late DateTime _start;
  late DateTime _end;
  double _monthlyBill = 85.0;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _end = DateTime(now.year, now.month, now.day, now.hour);
    _start = _end.subtract(const Duration(hours: 3));
    _loadHistory();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _accountController.dispose();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    final state = context.read<AppState>();
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final list = await state.api.getOutageHistory(zip: state.zip, state: state.state);
      if (!mounted) return;
      setState(() {
        _recorded = list.where((i) => i.isResolved).toList();
        _loading = false;
        if (_recorded.isNotEmpty) {
          _select(_recorded.first.id);
        } else {
          _choice = _manualId;
        }
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = e.message;
        _loading = false;
        _choice = _manualId;
      });
    }
  }

  void _select(String id) {
    _choice = id;
    final rec = _recorded.where((r) => r.id == id).firstOrNull;
    if (rec != null) {
      // Start from Rollercoaster's record; the user can adjust to their own experience.
      _start = rec.startedAt;
      _end = rec.resolvedAt ?? DateTime.now();
    }
  }

  OutageIncidentRecord? get _incident {
    final zip = context.read<AppState>().zip ?? '';
    if (_choice == _manualId) {
      return OutageIncidentRecord(
        id: 'manual',
        serviceName: AppConstants.billedProviders[_manualProvider] ?? _manualProvider,
        serviceSlug: _manualProvider,
        zip: zip,
        startedAt: _start,
        resolvedAt: _end,
      );
    }
    final rec = _recorded.where((r) => r.id == _choice).firstOrNull;
    return rec?.copyWith(startedAt: _start, resolvedAt: _end, zip: zip);
  }

  Future<void> _pickTime({required bool isStart}) async {
    final current = isStart ? _start : _end;
    final date = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime.now().subtract(const Duration(days: 90)),
      lastDate: DateTime.now(),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(current));
    if (time == null || !mounted) return;
    final picked = DateTime(date.year, date.month, date.day, time.hour, time.minute);
    setState(() => isStart ? _start = picked : _end = picked);
  }

  void _copy(String text, String message) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating, backgroundColor: _panel),
    );
  }

  @override
  Widget build(BuildContext context) {
    final incident = _incident;
    final timesValid = _end.isAfter(_start);
    final prorated = incident != null && timesValid
        ? _creditService.calculateProratedCredit(monthlyBill: _monthlyBill, durationMinutes: incident.durationMinutes)
        : 0.0;
    final letter = incident != null && timesValid
        ? _creditService.generateClaimLetter(
            incident: incident,
            customerName: _nameController.text,
            accountNumber: _accountController.text,
            monthlyBill: _monthlyBill,
          )
        : '';
    final fmt = DateFormat('EEE MMM d, h:mm a');

    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      appBar: AppBar(
        backgroundColor: _panel,
        elevation: 0,
        title: const Text('Bill Credit Request', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Providers rarely credit outages automatically. Pick the outage, confirm the times, and copy a request to send through your provider\'s chat or account page.',
            style: TextStyle(fontSize: 13, color: Colors.white70),
          ),
          const SizedBox(height: 20),
          _heading('1. The outage'),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(child: CircularProgressIndicator(color: _accent)),
            )
          else ...[
            if (_loadError != null)
              _note('Couldn\'t load recorded outages: $_loadError Enter your outage below instead.', retry: _loadHistory)
            else if (_recorded.isEmpty)
              _note('Rollercoaster hasn\'t recorded a resolved outage for providers in your area recently. Enter yours below.'),
            ..._recorded.map((r) => _option(
                  id: r.id,
                  title: r.serviceName,
                  subtitle: '${r.areaLabel} · ${fmt.format(r.startedAt)} · ${r.formattedDuration}',
                )),
            _option(id: _manualId, title: 'My outage isn\'t listed', subtitle: 'Enter the provider and times yourself'),
          ],
          if (_choice == _manualId) ...[
            const SizedBox(height: 8),
            _box(
              DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: _manualProvider,
                  isExpanded: true,
                  dropdownColor: _panel,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                  items: AppConstants.billedProviders.entries
                      .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                      .toList(),
                  onChanged: (v) => setState(() => _manualProvider = v ?? _manualProvider),
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _timeButton('Started', fmt.format(_start), () => _pickTime(isStart: true))),
              const SizedBox(width: 10),
              Expanded(child: _timeButton('Ended', fmt.format(_end), () => _pickTime(isStart: false))),
            ],
          ),
          if (!timesValid)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('The end time must be after the start time.', style: TextStyle(color: Color(0xFFEF4444), fontSize: 12)),
            ),
          if (incident?.isRecorded == true)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Times start from Rollercoaster\'s record. Adjust them to when your own service was out.',
                style: TextStyle(fontSize: 11.5, color: Colors.grey),
              ),
            ),
          const SizedBox(height: 22),
          _heading('2. Your bill'),
          _box(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Monthly bill', style: TextStyle(color: Colors.grey, fontSize: 13)),
                    Text('\$${_monthlyBill.toInt()} / mo', style: const TextStyle(color: _accent, fontWeight: FontWeight.bold, fontSize: 16)),
                  ],
                ),
                Slider(
                  value: _monthlyBill,
                  min: 20,
                  max: 300,
                  divisions: 56,
                  activeColor: _accent,
                  inactiveColor: const Color(0xFF0F172A),
                  onChanged: (v) => setState(() => _monthlyBill = v),
                ),
                Row(
                  children: [
                    Expanded(child: _field(_nameController, 'Your name (optional)')),
                    const SizedBox(width: 8),
                    Expanded(child: _field(_accountController, 'Account # (optional)')),
                  ],
                ),
              ],
            ),
            padding: 16,
          ),
          const SizedBox(height: 16),
          _box(
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Prorated cost of the outage', style: TextStyle(fontSize: 12, color: Colors.grey)),
                    const SizedBox(height: 2),
                    Text('${incident?.formattedDuration ?? '0m'} of a 30-day month', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                  ],
                ),
                Text('\$${prorated.toStringAsFixed(2)}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.white)),
              ],
            ),
            padding: 14,
          ),
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              'Each provider decides how much to credit. This is what the lost time cost you, not a promised amount.',
              style: TextStyle(fontSize: 11.5, color: Colors.grey),
            ),
          ),
          const SizedBox(height: 22),
          _heading('3. Your request'),
          _box(
            SelectableText(letter, style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5, color: Colors.white70, height: 1.45)),
            padding: 14,
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 52,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2563EB),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              icon: const Icon(Icons.copy_rounded, color: Colors.white),
              label: const Text('Copy request', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white)),
              onPressed: letter.isEmpty ? null : () => _copy(letter, 'Request copied. Paste it into your provider\'s chat or message form.'),
            ),
          ),
          const SizedBox(height: 40),
        ],
      ),
    );
  }

  Widget _heading(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.white)),
      );

  Widget _box(Widget child, {double padding = 0}) => Container(
        width: double.infinity,
        padding: padding == 0 ? const EdgeInsets.symmetric(horizontal: 14) : EdgeInsets.all(padding),
        decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(12), border: Border.all(color: _edge)),
        child: child,
      );

  Widget _note(String text, {VoidCallback? retry}) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(10)),
        child: Row(
          children: [
            Expanded(child: Text(text, style: const TextStyle(fontSize: 12.5, color: Colors.white70))),
            if (retry != null) TextButton(onPressed: retry, child: const Text('Retry', style: TextStyle(color: _accent))),
          ],
        ),
      );

  Widget _option({required String id, required String title, required String subtitle}) {
    final selected = _choice == id;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: selected ? _accent : _edge, width: selected ? 1.5 : 1),
      ),
      child: ListTile(
        dense: true,
        onTap: () => setState(() => _select(id)),
        leading: Icon(selected ? Icons.radio_button_checked : Icons.radio_button_off, color: selected ? _accent : Colors.grey),
        title: Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
        subtitle: Text(subtitle, style: const TextStyle(color: Colors.grey, fontSize: 12)),
      ),
    );
  }

  Widget _timeButton(String label, String value, VoidCallback onTap) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(12), border: Border.all(color: _edge)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontSize: 11, color: Colors.grey)),
              const SizedBox(height: 2),
              Text(value, style: const TextStyle(fontSize: 13, color: Colors.white, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      );

  Widget _field(TextEditingController c, String label) => TextField(
        controller: c,
        style: const TextStyle(color: Colors.white, fontSize: 13),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: const TextStyle(color: Colors.grey, fontSize: 12),
          filled: true,
          fillColor: const Color(0xFF0F172A),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
        ),
        onChanged: (_) => setState(() {}),
      );
}
