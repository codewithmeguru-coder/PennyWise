import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import '../utils/formatters.dart';
import 'runway_plan.dart';

/// One phone notification: a title and a line of text.
@immutable
class RunwayMessage {
  const RunwayMessage(this.title, this.body);
  final String title;
  final String body;

  @override
  bool operator ==(Object other) =>
      other is RunwayMessage && other.title == title && other.body == body;

  @override
  int get hashCode => Object.hash(title, body);

  @override
  String toString() => '$title / $body';
}

/// The words of the "Make it last" reminders, kept apart so they can be
/// tested without a phone.
class RunwayMessages {
  RunwayMessages._();

  static String _money(int cents) => Formatters.currency(cents / 100);

  /// The morning reminder for [day], assuming nothing more is spent before
  /// then (it is scheduled ahead and the phone can't recount by itself).
  static RunwayMessage morning(RunwayStatus s, DateTime day) {
    if (s.leftCents <= 0) {
      return RunwayMessage(
        'Your plan money has run out',
        "You've spent ${_money(-s.leftCents)} more than planned. "
            'Open PennyWise to see where it went.',
      );
    }
    final perDay = _money(s.dailyCentsOn(day));
    final days = s.daysLeftOn(day);
    final end = Formatters.shortDate(s.plan.endDay);
    if (days <= 1) {
      return RunwayMessage(
        'Last day of your plan',
        '$perDay left for today. Well done for making it this far.',
      );
    }
    return RunwayMessage(
      days <= 3
          ? '$days days left: $perDay a day'
          : 'Safe to spend today: $perDay',
      '${_money(s.leftCents)} left to last $days days, until $end.',
    );
  }

  /// The morning after the end day.
  static const ended = RunwayMessage(
    'Your plan has ended',
    'Open PennyWise to see how it went.',
  );

  /// Shown when the pace says the money runs out early.
  static RunwayMessage paceWarning(RunwayStatus s) {
    if (s.leftCents <= 0) {
      return RunwayMessage(
        'Your plan money has run out',
        '${s.daysLeft} ${s.daysLeft == 1 ? 'day' : 'days'} still to go. '
            'Open PennyWise to plan the rest.',
      );
    }
    final day = Formatters.shortDate(s.runsOutOn!);
    return RunwayMessage(
      'Slow down to make it last',
      'At this pace your money runs out on $day, '
          '${s.daysShort} ${s.daysShort == 1 ? 'day' : 'days'} early. '
          'Aim for ${_money(s.dailyCents)} a day.',
    );
  }
}

/// Which reminders the user wants. Both on by default.
@immutable
class RunwayReminderSettings {
  const RunwayReminderSettings({this.morning = true, this.pace = true});
  final bool morning;
  final bool pace;

  bool get any => morning || pace;
}

/// Puts "Make it last" reminders on the phone.
///
/// Everything happens on the phone: reminders are scheduled ahead each time
/// PennyWise works out the plan (when it opens, and whenever a transaction
/// changes), so they use the figures from the last time it was open.
abstract class RunwayReminders {
  Future<RunwayReminderSettings> loadSettings();
  Future<void> saveSettings(RunwayReminderSettings settings);

  /// Asks Android for permission to show notifications (Android 13+).
  /// True when they may be shown.
  Future<bool> requestPermission();

  /// Replaces the scheduled reminders with ones for [status] (none when
  /// null), and shows the pace warning now if it is due.
  Future<void> sync(RunwayStatus? status, DateTime now);

  /// Removes every scheduled and shown reminder (sign-out, plan stopped).
  Future<void> cancelAll();
}

/// The morning reminders' hour.
const runwayMorningHour = 8;

/// Up to this many mornings are scheduled ahead.
const runwayMorningsAhead = 7;

/// When the morning reminders for [status] go off: each morning from now
/// (today if it isn't 8 yet) through the end day, at most a week ahead, and
/// the morning after the end.
List<(DateTime, RunwayMessage)> runwaySchedule(
    RunwayStatus status, DateTime now) {
  final out = <(DateTime, RunwayMessage)>[];
  final todayAt =
      DateTime(now.year, now.month, now.day, runwayMorningHour);
  var at = now.isBefore(todayAt)
      ? todayAt
      : DateTime(now.year, now.month, now.day + 1, runwayMorningHour);
  final end = status.plan.endDay;
  while (out.length < runwayMorningsAhead) {
    final day = DateTime(at.year, at.month, at.day);
    if (day.isAfter(end)) {
      if (day == DateTime(end.year, end.month, end.day + 1)) {
        out.add((at, RunwayMessages.ended));
      }
      break;
    }
    out.add((at, RunwayMessages.morning(status, day)));
    at = DateTime(at.year, at.month, at.day + 1, runwayMorningHour);
  }
  return out;
}

/// [RunwayReminders] with Android notifications
/// (flutter_local_notifications). Settings are kept on this phone, per user.
class LocalRunwayReminders implements RunwayReminders {
  LocalRunwayReminders({required this.uid, FlutterLocalNotificationsPlugin? plugin})
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final String uid;
  final FlutterLocalNotificationsPlugin _plugin;
  bool _ready = false;

  // Ids 7100–7108: the mornings and the pace warning.
  static const _firstMorningId = 7100;
  static const _paceId = 7108;

  String get _morningKey => 'runway.morning.$uid';
  String get _paceKey => 'runway.pace.$uid';
  String get _warnedKey => 'runway.paceWarnedOn.$uid';

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'make_it_last',
      'Make it last',
      channelDescription: 'Daily safe-to-spend amount and pace warnings',
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
      // Amounts stay off the lock screen when the phone hides private
      // notification content.
      visibility: NotificationVisibility.private,
    ),
  );

  Future<bool> _init() async {
    if (_ready) return true;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return false;
    }
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        ),
      );
      _ready = true;
    } catch (_) {
      _ready = false;
    }
    return _ready;
  }

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  @override
  Future<RunwayReminderSettings> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    return RunwayReminderSettings(
      morning: prefs.getBool(_morningKey) ?? true,
      pace: prefs.getBool(_paceKey) ?? true,
    );
  }

  @override
  Future<void> saveSettings(RunwayReminderSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_morningKey, settings.morning);
    await prefs.setBool(_paceKey, settings.pace);
  }

  @override
  Future<bool> requestPermission() async {
    if (!await _init()) return false;
    return await _android?.requestNotificationsPermission() ?? false;
  }

  @override
  Future<void> sync(RunwayStatus? status, DateTime now) async {
    if (!await _init()) return;
    final settings = await loadSettings();
    for (var i = 0; i < runwayMorningsAhead + 1; i++) {
      await _plugin.cancel(id: _firstMorningId + i);
    }
    if (status == null) {
      await _plugin.cancel(id: _paceId);
      return;
    }
    if (settings.morning) {
      var id = _firstMorningId;
      for (final (at, message) in runwaySchedule(status, now)) {
        await _plugin.zonedSchedule(
          id: id++,
          title: message.title,
          body: message.body,
          // The exact moment, given in UTC: no time zone database needed.
          scheduledDate: tz.TZDateTime.from(at, tz.UTC),
          notificationDetails: _details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
      }
    }
    // The pace warning: at most once a day, only while the plan runs.
    final due = !status.ended &&
        (status.pace == RunwayPace.tight || status.pace == RunwayPace.behind);
    if (settings.pace && due) {
      final prefs = await SharedPreferences.getInstance();
      final today = RunwayPlan.dayId(now);
      if (prefs.getString(_warnedKey) != today) {
        final m = RunwayMessages.paceWarning(status);
        await _plugin.show(
          id: _paceId,
          title: m.title,
          body: m.body,
          notificationDetails: _details,
        );
        await prefs.setString(_warnedKey, today);
      }
    }
  }

  @override
  Future<void> cancelAll() async {
    if (!await _init()) return;
    for (var i = 0; i <= _paceId - _firstMorningId; i++) {
      await _plugin.cancel(id: _firstMorningId + i);
    }
  }
}
