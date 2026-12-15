import 'package:flutter/material.dart';

import '../privacy/savings_privacy.dart';
import '../runway/runway_controller.dart';
import '../runway/runway_plan.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';

/// Home's "Make it last" card: how much can be spent each day for the
/// picked income to last until the plan's end day, and whether the current
/// pace gets there. Without a plan it offers to start one.
class RunwayCard extends StatelessWidget {
  const RunwayCard({
    super.key,
    required this.controller,
    required this.onOpenPlan,
  });

  final RunwayController controller;

  /// Opens the plan to start, edit or stop it.
  final VoidCallback onOpenPlan;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        if (!controller.isLoaded) return const SizedBox.shrink();
        if (controller.error case final e?) {
          return Card(
            child: ListTile(
              leading: Icon(Icons.cloud_off_rounded,
                  color: context.colors.textSecondary),
              title: const Text('Make it last'),
              subtitle: Text(e),
            ),
          );
        }
        final s = controller.status;
        if (s == null) return _Invite(onStart: onOpenPlan);
        return Card(
          key: const Key('runway-card'),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onOpenPlan,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: s.ended
                  ? _Ended(status: s, onNew: onOpenPlan, onClose: controller.stop)
                  : s.potCents == 0
                      ? _Empty(onEdit: onOpenPlan)
                      : _Running(status: s),
            ),
          ),
        );
      },
    );
  }
}

class _Title extends StatelessWidget {
  const _Title(this.text, {this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Icon(Icons.hourglass_bottom_rounded,
              size: 18, color: context.colors.primary),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: context.colors.textSecondary,
              ),
            ),
          ),
          ?trailing,
        ],
      );
}

class _Invite extends StatelessWidget {
  const _Invite({required this.onStart});
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) => Card(
        key: const Key('runway-invite'),
        child: ListTile(
          leading: Icon(Icons.hourglass_bottom_rounded,
              color: context.colors.primary),
          title: const Text('Make your money last'),
          subtitle: const Text(
              'Pick an income and a date. See how much you can spend each day.'),
          trailing: TextButton(onPressed: onStart, child: const Text('Start')),
          onTap: onStart,
        ),
      );
}

class _Running extends StatelessWidget {
  const _Running({required this.status});
  final RunwayStatus status;

  @override
  Widget build(BuildContext context) {
    final s = status;
    String money(double v) => SavingsPrivacy.money(context, v);
    final c = context.colors;
    final (color, icon, line) = switch (s.pace) {
      _ when s.leftCents <= 0 => (
          c.expense,
          Icons.error_rounded,
          'The money has run out, ${s.daysLeft} '
              '${s.daysLeft == 1 ? 'day' : 'days'} early',
        ),
      RunwayPace.tooEarly => (
          c.textSecondary,
          Icons.schedule_rounded,
          'Too early to tell your pace',
        ),
      RunwayPace.onTrack => (
          c.primary,
          Icons.check_circle_rounded,
          'At your pace it lasts until ${_date(s.plan.endDay)}',
        ),
      RunwayPace.tight || RunwayPace.behind => (
          s.pace == RunwayPace.tight ? c.warning : c.expense,
          Icons.warning_amber_rounded,
          'At your pace it lasts until ${_date(s.runsOutOn!)}, '
              '${s.daysShort} ${s.daysShort == 1 ? 'day' : 'days'} short',
        ),
    };
    final days = s.daysLeft;
    final over = s.leftTodayCents < 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Title('Make it last · until ${_date(s.plan.endDay)}',
            trailing: Icon(Icons.chevron_right_rounded, color: c.textSecondary)),
        const SizedBox(height: 8),
        Text('Safe to spend each day',
            style: TextStyle(color: c.textSecondary)),
        Text(
          money(s.daily),
          key: const Key('runway-daily'),
          style: TextStyle(
            fontSize: 30,
            fontWeight: FontWeight.w700,
            color: c.textPrimary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          over
              ? 'Today is ${money(-s.leftToday)} over'
              : '${money(s.leftToday)} left for today',
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: over ? c.expense : c.textPrimary,
          ),
        ),
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: s.potCents == 0
                ? 1
                : (s.spentCents / s.potCents).clamp(0.0, 1.0),
            minHeight: 8,
            color: color,
            backgroundColor: color.withValues(alpha: 0.15),
            semanticsLabel: 'Share of the money spent',
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '${money(s.left.clamp(0, double.infinity))} left · '
          '$days ${days == 1 ? 'day' : 'days'} to go',
          style: TextStyle(color: c.textSecondary, fontSize: 13),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                line,
                key: const Key('runway-pace'),
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: c.textPrimary,
                ),
              ),
            ),
          ],
        ),
        if (s.missingIncomes > 0) ...[
          const SizedBox(height: 6),
          Text(
            '${s.missingIncomes} picked '
            '${s.missingIncomes == 1 ? 'income was' : 'incomes were'} '
            'deleted and no longer count.',
            style: TextStyle(color: c.warning, fontSize: 12),
          ),
        ],
      ],
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onEdit});
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Title('Make it last'),
          const SizedBox(height: 8),
          const Text('The incomes in this plan were deleted. '
              'Pick new ones to keep it going.'),
          const SizedBox(height: 8),
          FilledButton(onPressed: onEdit, child: const Text('Edit plan')),
        ],
      );
}

class _Ended extends StatelessWidget {
  const _Ended({
    required this.status,
    required this.onNew,
    required this.onClose,
  });

  final RunwayStatus status;
  final VoidCallback onNew;
  final Future<void> Function() onClose;

  @override
  Widget build(BuildContext context) {
    final s = status;
    final c = context.colors;
    final early = s.daysEarly;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Title('Make it last · ended ${_date(s.plan.endDay)}'),
        const SizedBox(height: 8),
        Text(
          s.madeIt
              ? 'You made it ✅'
              : 'Ran out $early ${early == 1 ? 'day' : 'days'} early',
          key: const Key('runway-result'),
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: s.madeIt ? c.primary : c.expense,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          s.madeIt
              ? '${SavingsPrivacy.money(context, s.left)} to spare.'
              : 'Spent ${SavingsPrivacy.money(context, -s.left)} more than '
                  'the plan had.',
          style: TextStyle(color: c.textSecondary),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            // The app's filled buttons take all the width they can get, so in
            // a Row one must be told how much that is: without Expanded it
            // asked for endless width and broke the whole Home page.
            Expanded(
              child: FilledButton(
                onPressed: onNew,
                child: const Text('New plan'),
              ),
            ),
            const SizedBox(width: 8),
            TextButton(onPressed: onClose, child: const Text('Close')),
          ],
        ),
      ],
    );
  }
}

/// e.g. "31 Dec"; the year only when it isn't this year.
String _date(DateTime d) {
  final s = Formatters.shortDate(d);
  return d.year == DateTime.now().year ? s.substring(0, s.lastIndexOf(' ')) : s;
}
