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

/// Planned absences on every device (#30).
///
/// A plan made on the laptop has to be sent by the phone when the laptop is
/// off at eight in the morning. The register is the only place both reach, so
/// each plan is kept there as well, as an invisible reminder on the day of
/// the absence:
///
///     #dr-plan <id> <from>-<to> <yyyyMMddHHmm> <a|m> <signature>|<reason>
///
/// Every device (the app, Android's background check, the Windows service)
/// reconciles its own list with these reminders: plans it does not know are
/// taken over, plans whose reminder is gone were removed or entered elsewhere
/// and are dropped. Before an absence is sent, the register's absences are
/// looked at, so two devices due at the same minute do not both enter it
/// (planned_absences.dart); once entered, the reminder is deleted.
///
/// Like the other markers it is visible on the website, and the app never
/// shows it as an entry.
library;

import 'dart:developer';

import 'package:dr/absence_request.dart';
import 'package:dr/planned_absences.dart';
import 'package:dr/utc_date_time.dart';
import 'package:shared_preferences/shared_preferences.dart';

const planMarker = "#dr-plan";

typedef RegisterPost = Future<dynamic> Function(
    String path, Map<String, Object?> args);

bool isPlanMarkerText(String? text) =>
    text != null && text.startsWith("$planMarker ");

String _two(int n) => n.toString().padLeft(2, "0");

String encodePlanMarker(PlannedAbsence a) {
  final t = a.sendAt;
  final head = "$planMarker ${a.id} ${a.fromHour}-${a.toHour} "
      "${t.year}${_two(t.month)}${_two(t.day)}${_two(t.hour)}${_two(t.minute)} "
      "${a.autoEnter ? "a" : "m"} "
      "${a.signature.replaceAll("|", "/")}|";
  // The register keeps 210 characters; the reason gives way.
  final room = 205 - head.length;
  final reason = a.reason.length > room
      ? a.reason.substring(0, room < 0 ? 0 : room)
      : a.reason;
  return "$head$reason";
}

PlannedAbsence? decodePlanMarker(String text, UtcDateTime day, int? remoteId) {
  if (!isPlanMarkerText(text)) return null;
  try {
    final rest = text.substring(planMarker.length + 1);
    final parts = rest.split(" ");
    if (parts.length < 4) return null;
    final id = parts[0];
    final hours = parts[1].split("-");
    final stamp = parts[2];
    final auto = parts[3] == "a";
    final tail = parts.skip(4).join(" ");
    final bar = tail.indexOf("|");
    return PlannedAbsence(
      id: id,
      date: day,
      fromHour: int.parse(hours[0]),
      toHour: int.parse(hours[1]),
      signature: bar < 0 ? tail : tail.substring(0, bar),
      reason: bar < 0 ? "" : tail.substring(bar + 1),
      autoEnter: auto,
      sendAt: DateTime(
        int.parse(stamp.substring(0, 4)),
        int.parse(stamp.substring(4, 6)),
        int.parse(stamp.substring(6, 8)),
        int.parse(stamp.substring(8, 10)),
        int.parse(stamp.substring(10, 12)),
      ),
      remoteId: remoteId,
    );
  } catch (e) {
    log("unreadable plan marker", error: e);
    return null;
  }
}

class PlannedAbsenceSync {
  PlannedAbsenceSync._();

  static const _deletedKey = "planned_absences_deleted_remote";
  static const _lastSyncKey = "planned_absences_last_sync";

  /// Set when a plan was added or removed here and the register does not
  /// know yet.
  static var dirty = false;

  /// Remembers a reminder to delete, for when the plan was removed offline.
  static Future<void> forget(PlannedAbsence absence) async {
    dirty = true;
    final rid = absence.remoteId;
    if (rid == null) return;
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_deletedKey) ?? [];
    await prefs.setStringList(_deletedKey, [...list, "$rid"]);
  }

  /// Whether it is time to look again: after a change here, or every
  /// [every] otherwise.
  static Future<bool> isDue(
      {Duration every = const Duration(minutes: 15)}) async {
    if (dirty) return true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final last = prefs.getInt(_lastSyncKey);
    return last == null ||
        DateTime.now().millisecondsSinceEpoch - last >= every.inMilliseconds;
  }

  /// Brings this device's plans and the register's reminders together.
  /// Returns false when the register could not be read.
  static Future<bool> run(RegisterPost post) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();

      // Removed here while offline.
      final deleted = prefs.getStringList(_deletedKey) ?? [];
      for (final rid in deleted) {
        await post("api/student/dashboard/delete_reminder",
            {"id": int.tryParse(rid) ?? rid});
      }
      await prefs.setStringList(_deletedKey, []);

      final dynamic dashboard =
          await post("api/student/dashboard/dashboard", {"viewFuture": true});
      if (dashboard is! List) return false;

      final remote = <String, PlannedAbsence>{};
      for (final dynamic day in dashboard) {
        if (day is! Map) continue;
        final date = DateTime.tryParse("${day["date"]}");
        if (date == null) continue;
        for (final dynamic item in day["items"] as List? ?? const []) {
          if (item is! Map) continue;
          final text = "${item["subtitle"] ?? ""}";
          final rid = item["id"] is int
              ? item["id"] as int
              : int.tryParse("${item["id"]}");
          final plan = decodePlanMarker(
              text, UtcDateTime(date.year, date.month, date.day), rid);
          if (plan != null) remote[plan.id] = plan;
        }
      }

      final local = await PlannedAbsenceStore.load();
      final localIds = {for (final a in local) a.id};

      // Written elsewhere: take them over.
      for (final plan in remote.values) {
        if (!localIds.contains(plan.id) && !plan.isOver) {
          await PlannedAbsenceStore.add(plan);
        }
      }

      for (final a in local) {
        if (a.status == PlannedAbsenceStatus.entered || a.isOver) continue;
        final there = remote[a.id];
        if (a.remoteId == null) {
          // New here: tell the others.
          final dynamic saved = await post(
            "api/student/dashboard/save_reminder",
            {"date": absenceDate(a.date), "text": encodePlanMarker(a)},
          );
          final rid = saved is Map
              ? (saved["id"] is int
                  ? saved["id"] as int
                  : int.tryParse("${saved["id"]}"))
              : null;
          if (rid != null) {
            await PlannedAbsenceStore.replace(a.copyWith(remoteId: rid));
          }
        } else if (there == null) {
          // Its reminder is gone: removed or entered on another device.
          await PlannedAbsenceStore.remove(a.id);
        } else if (there.autoEnter != a.autoEnter) {
          await PlannedAbsenceStore.replace(
              a.copyWith(autoEnter: there.autoEnter, remoteId: there.remoteId));
        }
      }

      dirty = false;
      await prefs.setInt(_lastSyncKey, DateTime.now().millisecondsSinceEpoch);
      return true;
    } catch (e, trace) {
      log("planned absence sync failed", error: e, stackTrace: trace);
      return false;
    }
  }
}
