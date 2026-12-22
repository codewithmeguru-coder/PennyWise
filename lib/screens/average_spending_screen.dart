import 'package:flutter/material.dart';

import '../data/transaction_store.dart';
import '../models/spend_period.dart';
import '../models/spending_average.dart';
import '../privacy/savings_privacy.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/empty_state.dart';

enum _Period {
  thisWeek('This week'),
  thisMonth('This month'),
  lastMonth('Last month'),
  thisYear('This year'),
  allTime('All time'),
  custom('Custom…');

  const _Period(this.label);
  final String label;
}

/// Average spending per day, week and month over a period the user picks,
/// their own start and end dates included. Read-only.
class AverageSpendingScreen extends StatefulWidget {
  const AverageSpendingScreen({super.key, required this.store});

  final TransactionStore store;

  @override
  State<AverageSpendingScreen> createState() => _AverageSpendingScreenState();
}

class _AverageSpendingScreenState extends State<AverageSpendingScreen> {
  var _period = _Period.thisMonth;
  DateTimeRange? _range;

  /// First and last day of the period chosen. Days to come are left out by
  /// [SpendingAverage].
  (DateTime, DateTime) _bounds(DateTime now) => switch (_period) {
    _Period.thisWeek => (
      PeriodRange.containing(SpendPeriod.week, now).start,
      now,
    ),
    _Period.thisMonth => (DateTime(now.year, now.month), now),
    _Period.lastMonth => (
      DateTime(now.year, now.month - 1),
      DateTime(now.year, now.month, 0),
    ),
    _Period.thisYear => (DateTime(now.year), now),
    _Period.allTime => (DateTime(1970), now),
    _Period.custom => (_range!.start, _range!.end),
  };

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: _range,
    );
    if (picked != null && mounted) {
      setState(() {
        _range = picked;
        _period = _Period.custom;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Average spending')),
      body: ListenableBuilder(
        listenable: widget.store,
        builder: (context, _) => _body(context),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final store = widget.store;
    if (store.error != null) {
      return EmptyState(
        icon: Icons.cloud_off_rounded,
        title: 'Couldn\'t load transactions',
        message: store.error!,
        actionLabel: 'Retry',
        onAction: store.retry,
      );
    }
    if (store.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    final now = DateTime.now();
    final (from, to) = _bounds(now);
    final average = SpendingAverage.between(
      transactions: store.transactions,
      from: from,
      to: to,
      now: now,
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final p in _Period.values)
              ChoiceChip(
                label: Text(p.label),
                selected: _period == p,
                onSelected: (_) => p == _Period.custom
                    ? _pickRange()
                    : setState(() => _period = p),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (average == null)
          const EmptyState(
            icon: Icons.calculate_outlined,
            title: 'Nothing to average',
            message:
                'No transactions are saved up to the end of this period. '
                'Try another one.',
          )
        else
          ..._result(context, average),
      ],
    );
  }

  List<Widget> _result(BuildContext context, SpendingAverage a) {
    final secondary = TextStyle(
      fontSize: 12,
      color: context.colors.textSecondary,
    );
    String days(int n) => '$n ${n == 1 ? 'day' : 'days'}';

    Widget row(String key, String label, double value, {bool estimate = false}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label),
                    if (estimate) Text('Estimate at this pace', style: secondary),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // Very large amounts shrink to fit a narrow phone.
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    SavingsPrivacy.money(context, value),
                    key: Key('average-$key'),
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );

    return [
      Text(
        '${Formatters.shortDate(a.firstDay)} – '
        '${Formatters.shortDate(a.lastDay)} · ${days(a.days)}',
        style: TextStyle(color: context.colors.textSecondary),
      ),
      if (a.startsLate && _period != _Period.allTime)
        Text('Counted from your first saved transaction.', style: secondary),
      const SizedBox(height: 12),
      Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Column(
            children: [
              row('day', 'Per day', a.perDay),
              row('week', 'Per week', a.perWeek, estimate: a.weekIsEstimate),
              row('month', 'Per month', a.perMonth,
                  estimate: a.monthIsEstimate),
              const Divider(),
              row('total', 'Total spent', a.total),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      Text(
        'You spent on ${a.spendingDays} of ${days(a.days)}. Days with no '
        'spending count too, and so does today. Fees and interest are '
        'included; transfers, savings and loan principal are not.',
        style: secondary,
      ),
    ];
  }
}
