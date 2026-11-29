import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/data_exception.dart';
import '../data/transaction_store.dart';
import 'runway_plan.dart';
import 'runway_reminders.dart';
import 'runway_repository.dart';

/// The signed-in user's "Make it last" plan and how it is going, kept up to
/// date as transactions change. Also keeps the phone's reminders in step.
class RunwayController extends ChangeNotifier {
  RunwayController({
    required this._repository,
    required this._store,
    required this.reminders,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    _sub = _repository.watch().listen(
      (plan) {
        _plan = plan;
        _loaded = true;
        _error = null;
        _changed();
      },
      onError: (Object e) {
        _loaded = true;
        _error = e is DataException ? e.message : 'Couldn\'t load your plan.';
        notifyListeners();
      },
    );
    _store.addListener(_changed);
  }

  final RunwayRepository _repository;
  final TransactionStore _store;
  final RunwayReminders reminders;
  final DateTime Function() _clock;
  StreamSubscription<RunwayPlan?>? _sub;

  RunwayPlan? _plan;
  bool _loaded = false;
  String? _error;
  RunwayStatus? _status;
  String? _syncedFor;

  RunwayPlan? get plan => _plan;
  bool get isLoaded => _loaded;
  String? get error => _error;

  /// The plan's numbers right now; null without a plan.
  RunwayStatus? get status {
    final plan = _plan;
    if (plan == null) return null;
    final now = _clock();
    final cached = _status;
    // Worked out again on a new day, even if nothing else changed.
    if (cached != null && RunwayPlan.dayId(cached.today) == RunwayPlan.dayId(now)) {
      return cached;
    }
    return _status = RunwayStatus.of(plan, _store.transactions, now);
  }

  DateTime now() => _clock();

  void _changed() {
    _status = null;
    notifyListeners();
    unawaited(_syncReminders());
  }

  /// Reschedules the reminders when the figures they show changed.
  Future<void> _syncReminders({bool force = false}) async {
    if (!_loaded || _store.isLoading) return;
    final s = status;
    final key = s == null
        ? 'none'
        : '${s.plan.endDayId}|${s.leftCents}|${s.dailyCents}|${s.pace}|'
            '${RunwayPlan.dayId(s.today)}';
    if (!force && key == _syncedFor) return;
    _syncedFor = key;
    try {
      await reminders.sync(s, _clock());
    } catch (_) {
      // Reminders are a convenience: the plan works without them.
      _syncedFor = null;
    }
  }

  /// Saves [plan] (replacing any other) and its reminder choices.
  Future<void> save(RunwayPlan plan, RunwayReminderSettings settings) async {
    await _repository.save(plan);
    await reminders.saveSettings(settings);
    if (settings.any) await reminders.requestPermission();
    await _syncReminders(force: true);
  }

  /// Stops the plan and its reminders.
  Future<void> stop() async {
    await _repository.delete();
    await reminders.cancelAll();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _store.removeListener(_changed);
    // Signed out: the next person on this phone gets none of these.
    unawaited(reminders.cancelAll().catchError((_) {}));
    super.dispose();
  }
}
