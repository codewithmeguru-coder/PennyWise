import 'dart:async';

import 'package:pennywise/runway/runway_plan.dart';
import 'package:pennywise/runway/runway_reminders.dart';
import 'package:pennywise/runway/runway_repository.dart';

/// In-memory [RunwayRepository] so widget tests don't need Firestore.
class FakeRunwayRepository implements RunwayRepository {
  FakeRunwayRepository([this.plan]);

  RunwayPlan? plan;
  final _changes = StreamController<void>.broadcast();

  @override
  Stream<RunwayPlan?> watch() async* {
    yield plan;
    yield* _changes.stream.map((_) => plan);
  }

  @override
  Future<void> save(RunwayPlan plan) async {
    this.plan = plan;
    _changes.add(null);
  }

  @override
  Future<void> delete() async {
    plan = null;
    _changes.add(null);
  }
}

/// [RunwayReminders] that records what it was asked to do.
class FakeRunwayReminders implements RunwayReminders {
  RunwayReminderSettings settings = const RunwayReminderSettings();
  final synced = <RunwayStatus?>[];
  int permissionRequests = 0;
  int cancels = 0;

  @override
  Future<RunwayReminderSettings> loadSettings() async => settings;

  @override
  Future<void> saveSettings(RunwayReminderSettings settings) async =>
      this.settings = settings;

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    return true;
  }

  @override
  Future<void> sync(RunwayStatus? status, DateTime now) async =>
      synced.add(status);

  @override
  Future<void> cancelAll() async => cancels++;
}
