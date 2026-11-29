import 'package:flutter/material.dart';

import '../data/data_exception.dart';
import '../data/transaction_store.dart';
import '../models/transaction_model.dart';
import '../privacy/savings_privacy.dart';
import '../runway/runway_controller.dart';
import '../runway/runway_plan.dart';
import '../runway/runway_reminders.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';

/// Start, change or stop the "Make it last" plan: tick the incomes the
/// money comes from, pick the day it must last until, and choose reminders.
class RunwayPlanScreen extends StatefulWidget {
  const RunwayPlanScreen({
    super.key,
    required this.controller,
    required this.store,
  });

  final RunwayController controller;
  final TransactionStore store;

  /// Incomes this far back can be picked.
  static const lookBackDays = 90;

  @override
  State<RunwayPlanScreen> createState() => _RunwayPlanScreenState();
}

class _RunwayPlanScreenState extends State<RunwayPlanScreen> {
  late final RunwayPlan? _existing = _running(widget.controller);
  late final Set<String> _picked = {...?_existing?.incomeIds};
  late DateTime _endDay = _existing?.endDay ?? _defaultEnd(widget.controller.now());
  RunwayReminderSettings _reminders = const RunwayReminderSettings();
  bool _saving = false;

  /// An ended plan is a starting point only: a new plan starts empty.
  static RunwayPlan? _running(RunwayController c) =>
      c.status?.ended ?? true ? null : c.plan;

  /// The month's last day; on that day, next month's.
  static DateTime _defaultEnd(DateTime now) {
    final last = DateTime(now.year, now.month + 1, 0);
    return last.day == now.day ? DateTime(now.year, now.month + 2, 0) : last;
  }

  @override
  void initState() {
    super.initState();
    widget.controller.reminders.loadSettings().then((s) {
      if (mounted) setState(() => _reminders = s);
    }).catchError((_) {});
  }

  List<TransactionModel> _incomes() {
    final now = widget.controller.now();
    final from = DateTime(now.year, now.month, now.day - RunwayPlanScreen.lookBackDays);
    return [
      for (final t in widget.store.transactions)
        if (t.type == TransactionType.income &&
            (!t.date.isBefore(from) || _picked.contains(t.id)))
          t,
    ];
  }

  Future<void> _pickEnd() async {
    final now = widget.controller.now();
    final today = DateTime(now.year, now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: _endDay.isBefore(today) ? today : _endDay,
      firstDate: today,
      lastDate: DateTime(today.year + 1, today.month, today.day),
      helpText: 'Make it last until',
    );
    if (picked != null) setState(() => _endDay = picked);
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await widget.controller.save(
        RunwayPlan(incomeIds: _picked.toList(), endDay: _endDay),
        _reminders,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Plan saved')));
    } on DataException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _stop() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Stop this plan?'),
        content: const Text(
            'Its reminders stop too. Your transactions stay as they are.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Stop plan'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await widget.controller.stop();
      if (mounted) Navigator.of(context).pop();
    } on DataException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final incomes = _incomes();
    final draft = RunwayPlan(incomeIds: _picked.toList(), endDay: _endDay);
    final preview = _picked.isEmpty
        ? null
        : RunwayStatus.of(draft, widget.store.transactions, widget.controller.now());
    final tooMany = _picked.length > RunwayPlan.maxIncomes;
    String money(double v) => SavingsPrivacy.money(context, v);

    return Scaffold(
      appBar: AppBar(
        title: Text(_existing == null ? 'New plan' : 'Your plan'),
        actions: [
          if (_existing != null)
            TextButton(
              key: const Key('runway-stop'),
              onPressed: _saving ? null : _stop,
              child: const Text('Stop plan'),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
        children: [
          Text(
            'Which money should last?',
            style: TextStyle(fontWeight: FontWeight.w700, color: c.textPrimary, fontSize: 16),
          ),
          const SizedBox(height: 4),
          Text(
            'Tick only the incomes this plan is for, like your salary.',
            style: TextStyle(color: c.textSecondary),
          ),
          const SizedBox(height: 8),
          if (incomes.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'No income in the last ${RunwayPlanScreen.lookBackDays} days. '
                  'Add one first, then come back.',
                  style: TextStyle(color: c.textSecondary),
                ),
              ),
            )
          else
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final t in incomes)
                    CheckboxListTile(
                      key: Key('runway-income-${t.id}'),
                      value: _picked.contains(t.id),
                      onChanged: (on) => setState(() {
                        on == true ? _picked.add(t.id) : _picked.remove(t.id);
                      }),
                      title: Text(t.description,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(Formatters.shortDate(t.date)),
                      secondary: Text(
                        money(t.amount),
                        style: TextStyle(
                            fontWeight: FontWeight.w600, color: c.income),
                      ),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 20),
          Text(
            'Make it last until',
            style: TextStyle(fontWeight: FontWeight.w700, color: c.textPrimary, fontSize: 16),
          ),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              key: const Key('runway-end'),
              leading: const Icon(Icons.event_rounded),
              title: Text(Formatters.fullDate(_endDay)),
              trailing: const Text('Change'),
              onTap: _pickEnd,
            ),
          ),
          if (preview != null) ...[
            const SizedBox(height: 12),
            Card(
              color: c.primary.withValues(alpha: 0.08),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  key: const Key('runway-preview'),
                  preview.leftCents <= 0
                      ? 'You have already spent ${money(preview.spent)} since '
                          '${Formatters.shortDate(preview.start)}, more than '
                          'the ${money(preview.pot)} picked.'
                      : '${money(preview.left)} left for ${preview.daysLeft} '
                          '${preview.daysLeft == 1 ? 'day' : 'days'}: about '
                          '${money(preview.daily)} a day.',
                  style: TextStyle(fontWeight: FontWeight.w600, color: c.textPrimary),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
              child: Text(
                'Counts all your spending from '
                '${Formatters.shortDate(preview.start)} (the earliest income '
                'picked). Transfers and savings don\'t count.',
                style: TextStyle(color: c.textSecondary, fontSize: 12),
              ),
            ),
          ],
          const SizedBox(height: 20),
          Text(
            'Reminders',
            style: TextStyle(fontWeight: FontWeight.w700, color: c.textPrimary, fontSize: 16),
          ),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  key: const Key('runway-morning'),
                  value: _reminders.morning,
                  onChanged: (on) => setState(() => _reminders =
                      RunwayReminderSettings(morning: on, pace: _reminders.pace)),
                  title: const Text('Morning reminder'),
                  subtitle: const Text("8 AM: today's safe amount"),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  key: const Key('runway-pace-switch'),
                  value: _reminders.pace,
                  onChanged: (on) => setState(() => _reminders =
                      RunwayReminderSettings(morning: _reminders.morning, pace: on)),
                  title: const Text('Pace warning'),
                  subtitle: const Text('When your spending would run out early'),
                ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            key: const Key('runway-save'),
            onPressed: _picked.isEmpty || tooMany || _saving ? null : _save,
            child: Text(tooMany
                ? 'Pick up to ${RunwayPlan.maxIncomes} incomes'
                : _picked.isEmpty
                    ? 'Tick an income first'
                    : 'Save plan'),
          ),
        ),
      ),
    );
  }
}
