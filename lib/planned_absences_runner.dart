// Copyright (C) 2026 Laurin Feichter
//
// This file is part of digitales_register.
//
// digitales_register is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// digitales_register is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with digitales_register.  If not, see <http://www.gnu.org/licenses/>.

/// Sends the planned absences (#30) when they are due: from the open app
/// every minute, and on Android from an exact alarm while it is closed. The
/// Windows service runs [runDuePlannedAbsences] in its loop as well.
library;

import 'dart:async';
import 'dart:developer';
import 'dart:io';
import 'dart:ui';

import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';
import 'package:dr/background/credentials.dart';
import 'package:dr/i18n.dart';
import 'package:dr/notifications/notification_service.dart';
import 'package:dr/notifications/register_api.dart';
import 'package:dr/planned_absence_sync.dart';
import 'package:dr/planned_absences.dart';
import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _alarmId = 2411;

/// Notification ids for entered absences: one per day, never colliding with
/// the register's notification ids (those are database ids, far below).
int _notificationId(PlannedAbsence a) =>
    1900000000 + a.date.year % 100 * 10000 + a.date.month * 100 + a.date.day;

Future<void> announceEntered(List<PlannedAbsence> entered) async {
  for (final absence in entered) {
    await LocalNotificationService.show(
      id: _notificationId(absence),
      title: tr("Abwesenheit eingetragen"),
      body: tr("{0}, " "{1}.–{2}. Stunde – wie geplant.", [
        DateFormat("EEEE d.M.", dateLocale).format(absence.date),
        absence.fromHour,
        absence.toHour
      ]),
    );
  }
}

/// For the background checks, logged in already: take over the plans made
/// on other devices, send what is due, put the next one on the alarm clock.
Future<void> syncAndRunPlannedAbsences(RegisterApi api,
    {bool forceSync = false}) async {
  RegisterPost post =
      (path, args) => api.post(path, Map<String, dynamic>.from(args));
  if (forceSync ||
      await PlannedAbsenceSync.isDue(every: const Duration(minutes: 10))) {
    await PlannedAbsenceSync.run(post);
  }
  await runDuePlannedAbsences(api);
  await schedulePlannedAbsenceWakeups();
}

Future<List<PlannedAbsence>> runDuePlannedAbsences(
    [RegisterApi? loggedIn]) async {
  final pending = (await PlannedAbsenceStore.load()).where((a) => a.isDue);
  if (pending.isEmpty) return const [];
  var api = loggedIn;
  var own = false;
  try {
    if (api == null || !api.loggedIn) {
      final credentials = await readStoredCredentials();
      if (credentials == null) return const [];
      api = RegisterApi(url: credentials.url);
      own = true;
      if (!await api.login(credentials.user, credentials.pass)) {
        return const [];
      }
    }
    final client = api;
    final entered = await PlannedAbsenceStore.runDue(
        (path, args) => client.post(path, Map<String, dynamic>.from(args)));
    await announceEntered(entered);
    return entered;
  } finally {
    if (own) api?.close();
  }
}

const _watchKey = "planned_absences_watch";

/// Whether planned absences are switched on in the app; remembered for the
/// background, which has no settings of its own.
Future<void> rememberPlannedAbsencesOn(bool on) async {
  final prefs = await SharedPreferences.getInstance();
  if (prefs.getBool(_watchKey) == on) return;
  await prefs.setBool(_watchKey, on);
  await schedulePlannedAbsenceWakeups();
}

Future<bool> plannedAbsencesWatched() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  return prefs.getBool(_watchKey) == true;
}

/// Android's regular check does not wake a sleeping phone, so a plan made on
/// the laptop in the evening could stay unknown to the phone until long after
/// the first lesson. With planned absences on, the phone therefore also
/// wakes up before school (6:30 and 7:35) to look for new plans.
Future<DateTime?> _nextMorningLook() async {
  if (!await plannedAbsencesWatched()) return null;
  final now = DateTime.now();
  for (var d = 0; d < 8; d++) {
    for (final (h, m) in const [(6, 30), (7, 35)]) {
      final t = DateTime(now.year, now.month, now.day + d, h, m);
      if (t.isAfter(now) && t.weekday != DateTime.sunday) return t;
    }
  }
  return null;
}

/// Puts the next due moment on Android's alarm clock. Elsewhere the app's
/// timer and the Windows service look by themselves.
Future<void> schedulePlannedAbsenceWakeups() async {
  if (!Platform.isAndroid) return;
  try {
    await AndroidAlarmManager.initialize();
    final due = await PlannedAbsenceStore.nextSendAt();
    final look = await _nextMorningLook();
    final next = due == null
        ? look
        : look == null || due.isBefore(look)
            ? due
            : look;
    if (next == null) {
      await AndroidAlarmManager.cancel(_alarmId);
      return;
    }
    final at = next.isBefore(DateTime.now())
        ? DateTime.now().add(const Duration(seconds: 30))
        : next;
    try {
      await AndroidAlarmManager.oneShotAt(
        at,
        _alarmId,
        plannedAbsenceAlarm,
        exact: true,
        wakeup: true,
        allowWhileIdle: true,
        rescheduleOnReboot: true,
      );
    } catch (e) {
      // No exact alarms allowed: a little late is better than never.
      log("exact alarm refused, using an inexact one", error: e);
      await AndroidAlarmManager.oneShotAt(
        at,
        _alarmId,
        plannedAbsenceAlarm,
        wakeup: true,
        allowWhileIdle: true,
        rescheduleOnReboot: true,
      );
    }
    log("planned absence alarm at $at");
  } catch (e, trace) {
    log("could not schedule the planned absence alarm",
        error: e, stackTrace: trace);
  }
}

@pragma("vm:entry-point")
Future<void> plannedAbsenceAlarm() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  RegisterApi? api;
  try {
    await applyRememberedLanguage();
    await LocalNotificationService.init();
    final credentials = await readStoredCredentials();
    if (credentials == null) return;
    api = RegisterApi(url: credentials.url);
    if (!await api.login(credentials.user, credentials.pass)) return;
    // New plans from the other devices first, then what is due.
    await syncAndRunPlannedAbsences(api, forceSync: true);
  } catch (e, trace) {
    log("planned absence alarm failed", error: e, stackTrace: trace);
  } finally {
    api?.close();
    // The next one, or a retry of a failed one.
    await schedulePlannedAbsenceWakeups();
  }
}

Timer? _timer;
Future<void> Function()? _tick;

/// After a login (#42): the plans of that account, synced and checked now
/// rather than within the minute. A switch to another account puts the
/// plans of the one before aside.
Future<void> plannedAbsencesAfterLogin(String owner) async {
  try {
    if (await PlannedAbsenceStore.switchOwner(owner)) {
      PlannedAbsenceSync.dirty = true;
    }
    // A plan the old account had due must not be sent by the new one: the
    // alarm is put on the new list.
    await schedulePlannedAbsenceWakeups();
  } catch (e, trace) {
    log("planned absences after login failed", error: e, stackTrace: trace);
  }
}

/// Syncs and sends what is due now instead of within the minute.
Future<void> checkPlannedAbsencesNow() async => _tick?.call();

var _ticking = false;

/// While the app is open: look every minute, through the app's own
/// connection [send].
void startPlannedAbsenceTimer(
  Future<dynamic> Function(String path, Map<String, Object?> args) send, {
  void Function(List<PlannedAbsence> entered)? onEntered,
  bool Function()? ready,
  bool Function()? switchedOn,
}) {
  _timer?.cancel();
  Future<void> tick() async {
    if (ready != null && !ready()) return;
    // One at a time: a tick right after a login meets the regular one.
    if (_ticking) return;
    _ticking = true;
    try {
      if (switchedOn != null) await rememberPlannedAbsencesOn(switchedOn());
      // Plans from the other devices, and this one's to them.
      if (await PlannedAbsenceSync.isDue()) {
        await PlannedAbsenceSync.run(send);
        await schedulePlannedAbsenceWakeups();
      }
      final due = (await PlannedAbsenceStore.load()).where((a) => a.isDue);
      if (due.isEmpty) return;
      final entered = await PlannedAbsenceStore.runDue(send);
      if (entered.isNotEmpty) {
        await announceEntered(entered);
        onEntered?.call(entered);
      }
      await schedulePlannedAbsenceWakeups();
    } catch (e, trace) {
      log("planned absence tick failed", error: e, stackTrace: trace);
    } finally {
      _ticking = false;
    }
  }

  _tick = tick;
  unawaited(tick());
  _timer = Timer.periodic(const Duration(minutes: 1), (_) => tick());
}
