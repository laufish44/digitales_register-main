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

/// Two reminders taken over from Tobias Bucci's fork (#38): the evening
/// before a test, and on chosen weekdays one for signing up to the Mensa.
///
/// Like the evening summary they run wherever the app happens to be awake —
/// the open app every minute, the background checks otherwise — and each is
/// posted at most once a day.
library;

import 'package:dr/i18n.dart';
import 'dart:developer';

import 'package:dr/hidden_entries.dart';
import 'package:dr/notifications/notification_service.dart';
import 'package:dr/notifications/notification_store.dart';
import 'package:dr/reminder_kind.dart';
import 'package:dr/util.dart';

const examReminderNotificationId = 0x7ffffff1;
const mensaReminderNotificationId = 0x7ffffff2;

class DailyReminders {
  DailyReminders._();

  /// What the background needs from the settings.
  static Map<String, Object?> settingsOf({
    required bool examEnabled,
    required int examMinutes,
    required bool mensaEnabled,
    required int mensaMinutes,
    required List<int> mensaWeekdays,
  }) =>
      {
        "exam": examEnabled,
        "examMinutes": examMinutes,
        "mensa": mensaEnabled,
        "mensaMinutes": mensaMinutes,
        "mensaDays": mensaWeekdays,
      };

  /// The tests of the day after [now] in the raw dashboard: the register's
  /// own and the ones entered oneself (#32).
  static List<String> testsTomorrow(List<dynamic>? dashboard, DateTime now) {
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final iso = "${tomorrow.year}-${tomorrow.month.toString().padLeft(2, "0")}-"
        "${tomorrow.day.toString().padLeft(2, "0")}";
    final hidden = hiddenKeysInRaw(dashboard);
    final tests = <String>[];
    for (final dynamic rawDay in dashboard ?? const <dynamic>[]) {
      if (rawDay is! Map || getString(rawDay["date"]) != iso) continue;
      for (final dynamic item
          in getList(rawDay["items"]) ?? const <dynamic>[]) {
        if (item is! Map) continue;
        final type = getString(item["type"]);
        if (hidden.contains("$type:${getInt(item["id"])}")) continue;
        final subtitle = getString(item["subtitle"]) ?? "";
        final subject = getString(item["label"]) ?? "";
        if (type == "gradeGroup" && item["homework"] == 0) {
          final title = getString(item["title"]) ?? tr("Test");
          tests.add(
              subject.isEmpty ? title : tr("{0} in {1}", [title, subject]));
        } else if (type == "homework" &&
            reminderKindOfText(subtitle) == ReminderKind.test) {
          final text = stripReminderKind(subtitle).split(" [#").first.trim();
          tests.add(subject.isEmpty ? text : "$text ($subject)");
        }
      }
    }
    return tests;
  }

  static String _today(DateTime now) => "${now.year}-${now.month}-${now.day}";

  /// Never throws. [loadDashboard] is only called when a test reminder is due.
  static Future<void> runIfDue({
    required DateTime now,
    required Future<List<dynamic>?> Function() loadDashboard,
  }) async {
    try {
      if (!await NotificationStore.enabled) return;
      final settings = await NotificationStore.dailyReminders;
      final minutes = now.hour * 60 + now.minute;
      final today = _today(now);

      if (settings["mensa"] == true &&
          minutes >= ((settings["mensaMinutes"] as int?) ?? 570) &&
          ((settings["mensaDays"] as List?) ?? const [1, 2, 3, 4, 5])
              .contains(now.weekday) &&
          await NotificationStore.lastDayOf("mensa") != today) {
        await NotificationStore.setLastDayOf("mensa", today);
        await LocalNotificationService.show(
          id: mensaReminderNotificationId,
          title: tr("Mensa"),
          body: tr("Hast du dich schon für die Mensa angemeldet?"),
        );
      }

      if (settings["exam"] == true &&
          minutes >= ((settings["examMinutes"] as int?) ?? 19 * 60) &&
          await NotificationStore.lastDayOf("exam") != today) {
        final dashboard = await loadDashboard();
        if (dashboard == null) return; // Try again later.
        await NotificationStore.setLastDayOf("exam", today);
        final tests = testsTomorrow(dashboard, now);
        if (tests.isEmpty) return;
        await LocalNotificationService.show(
          id: examReminderNotificationId,
          title: tests.length == 1
              ? tr("Morgen ist ein Test")
              : tr("Morgen: {0} Tests", [tests.length]),
          body: tests.join("\n"),
        );
      }
    } catch (e, trace) {
      log("daily reminders failed", error: e, stackTrace: trace);
    }
  }
}
