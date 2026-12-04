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

/// Absences planned for oneself (#30).
///
/// A planned absence is a note "I will not be there on Friday, lessons 1–6"
/// that the register knows nothing about yet. The calendar marks those
/// lessons. When "automatisch eintragen" is on, the real announcement
/// (`absence_future`, the same request as "Abwesenheit melden") is sent once
/// the first planned lesson has begun — by the app while it is open, or by
/// the background check (Android's AlarmManager, the Windows service).
///
/// The plans are not part of the settings that travel through the register
/// (settings_sync.dart); they have their own invisible reminders
/// (planned_absence_sync.dart). The background isolates have no store, so
/// everything lives in shared_preferences as JSON.
///
/// The moment of sending is fixed when the absence is planned: the start of
/// the first lesson, plus the chosen offset, plus a random delay of up to the
/// chosen number of minutes — so it does not always land on the same minute.
library;

import 'package:dr/i18n.dart';
import 'dart:convert';
import 'dart:developer';
import 'dart:math' show Random;

import 'package:dr/absence_request.dart';
import 'package:dr/utc_date_time.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum PlannedAbsenceStatus { planned, entered, failed }

class PlannedAbsence {
  PlannedAbsence({
    required this.id,
    required this.date,
    required this.fromHour,
    required this.toHour,
    required this.reason,
    required this.signature,
    required this.autoEnter,
    required this.sendAt,
    this.status = PlannedAbsenceStatus.planned,
    this.attempts = 0,
    this.lastError,
    this.lastAttempt,
    this.remoteId,
  });

  final String id;

  /// The day, at midnight.
  final UtcDateTime date;

  /// First and last lesson, both included.
  final int fromHour, toHour;

  /// What goes to the register. The user writes it; the app never makes one up.
  final String reason, signature;

  /// Send the announcement by itself at [sendAt].
  final bool autoEnter;

  /// Local wall time the announcement is due.
  final DateTime sendAt;

  final PlannedAbsenceStatus status;
  final int attempts;
  final String? lastError;

  /// When the last try failed; the next one waits five minutes.
  final DateTime? lastAttempt;

  /// The invisible reminder in the register that carries this plan to the
  /// other devices (planned_absence_sync.dart); null until it is written.
  final int? remoteId;

  bool get isDue => isPending && !DateTime.now().isBefore(nextTry);

  /// Not done yet: tried again and again until the day after the absence,
  /// since teachers enter absences whenever they get round to it.
  bool get isPending =>
      autoEnter && status != PlannedAbsenceStatus.entered && !isOver;

  /// [sendAt], or after a failed try [retryInterval] later.
  DateTime get nextTry {
    final last = lastAttempt;
    if (last == null) return sendAt;
    final again = last.add(retryInterval);
    return again.isAfter(sendAt) ? again : sendAt;
  }

  static const retryInterval = Duration(minutes: 10);

  /// Whether the lesson [hour] of [day] is covered.
  bool covers(UtcDateTime day, int hour) =>
      day.year == date.year &&
      day.month == date.month &&
      day.day == date.day &&
      hour >= fromHour &&
      hour <= toHour;

  bool isOn(UtcDateTime day) =>
      day.year == date.year && day.month == date.month && day.day == date.day;

  /// A day after the absence there is nothing left to do with it.
  bool get isOver => DateTime.now()
      .isAfter(DateTime(date.year, date.month, date.day + 1, 23, 59));

  PlannedAbsence copyWith({
    PlannedAbsenceStatus? status,
    int? attempts,
    String? lastError,
    bool? autoEnter,
    DateTime? lastAttempt,
    int? remoteId,
    bool clearRemote = false,
  }) =>
      PlannedAbsence(
        id: id,
        date: date,
        fromHour: fromHour,
        toHour: toHour,
        reason: reason,
        signature: signature,
        autoEnter: autoEnter ?? this.autoEnter,
        sendAt: sendAt,
        status: status ?? this.status,
        attempts: attempts ?? this.attempts,
        lastError: lastError,
        lastAttempt: lastAttempt ?? this.lastAttempt,
        remoteId: clearRemote ? null : remoteId ?? this.remoteId,
      );

  Map<String, Object?> toJson() => {
        "id": id,
        "date": absenceDate(date),
        "from": fromHour,
        "to": toHour,
        "reason": reason,
        "signature": signature,
        "auto": autoEnter,
        "sendAt": sendAt.toIso8601String(),
        "status": status.name,
        "attempts": attempts,
        if (lastError != null) "error": lastError,
        if (lastAttempt != null) "lastAttempt": lastAttempt!.toIso8601String(),
        if (remoteId != null) "rid": remoteId,
      };

  static PlannedAbsence? fromJson(Object? json) {
    if (json is! Map) return null;
    try {
      final date = DateTime.parse(json["date"] as String);
      return PlannedAbsence(
        id: json["id"] as String,
        date: UtcDateTime(date.year, date.month, date.day),
        fromHour: json["from"] as int,
        toHour: json["to"] as int,
        reason: json["reason"] as String? ?? "",
        signature: json["signature"] as String? ?? "",
        autoEnter: json["auto"] as bool? ?? false,
        sendAt: DateTime.parse(json["sendAt"] as String),
        status: PlannedAbsenceStatus.values.firstWhere(
          (s) => s.name == json["status"],
          orElse: () => PlannedAbsenceStatus.planned,
        ),
        attempts: json["attempts"] as int? ?? 0,
        lastError: json["error"] as String?,
        remoteId: json["rid"] as int?,
        lastAttempt: json["lastAttempt"] is String
            ? DateTime.tryParse(json["lastAttempt"] as String)
            : null,
      );
    } catch (e) {
      log("skipping unreadable planned absence", error: e);
      return null;
    }
  }
}

/// When the announcement is sent, relative to the first planned lesson.
class PlannedAbsenceTiming {
  const PlannedAbsenceTiming({
    this.offsetMinutes = 2,
    this.randomMinutes = 6,
  });

  /// Minutes after the lesson starts; negative means before it.
  final int offsetMinutes;

  /// Up to this many minutes more, picked at random once per absence.
  final int randomMinutes;

  DateTime sendAt(UtcDateTime day, int lessonStartMinutes, {Random? random}) {
    final jitter = randomMinutes <= 0
        ? 0
        : (random ?? Random()).nextInt(randomMinutes * 60 + 1);
    return DateTime(day.year, day.month, day.day)
        .add(Duration(minutes: lessonStartMinutes + offsetMinutes))
        .add(Duration(seconds: jitter));
  }
}

class PlannedAbsenceStore {
  PlannedAbsenceStore._();

  static const _key = "planned_absences";
  static const _offsetKey = "planned_absences_offset";
  static const _randomKey = "planned_absences_random";

  /// The plans as the UI shows them; refreshed by [load] and every change.
  static final ValueNotifier<List<PlannedAbsence>> current =
      ValueNotifier(const []);

  static Future<SharedPreferences> get _prefs async {
    final prefs = await SharedPreferences.getInstance();
    // Another isolate (the background check) may have written meanwhile.
    await prefs.reload();
    return prefs;
  }

  static Future<List<PlannedAbsence>> load() async {
    final raw = (await _prefs).getString(_key);
    var list = <PlannedAbsence>[];
    if (raw != null) {
      try {
        list = (jsonDecode(raw) as List)
            .map(PlannedAbsence.fromJson)
            .whereType<PlannedAbsence>()
            .toList();
      } catch (e) {
        log("planned absences unreadable", error: e);
      }
    }
    list.sort((a, b) => a.sendAt.compareTo(b.sendAt));
    current.value = List.unmodifiable(list);
    return list;
  }

  static Future<void> _save(List<PlannedAbsence> list) async {
    // Past ones fall away by themselves.
    final kept = list.where((a) => !a.isOver).toList()
      ..sort((a, b) => a.sendAt.compareTo(b.sendAt));
    await (await _prefs)
        .setString(_key, jsonEncode([for (final a in kept) a.toJson()]));
    current.value = List.unmodifiable(kept);
  }

  static Future<void> add(PlannedAbsence absence) async {
    final list = await load();
    list.removeWhere((a) => a.id == absence.id);
    list.add(absence);
    await _save(list);
  }

  static Future<void> remove(String id) async {
    final list = await load();
    list.removeWhere((a) => a.id == id);
    await _save(list);
  }

  static Future<void> replace(PlannedAbsence absence) async {
    final list = await load();
    final index = list.indexWhere((a) => a.id == absence.id);
    if (index == -1) return;
    list[index] = absence;
    await _save(list);
  }

  static const _ownerKey = "planned_absences_owner";

  /// What belongs to one account and is put aside on a switch (#42): the
  /// plans, and what planned_absence_sync.dart keeps for them.
  static const _perAccount = [
    _key,
    "planned_absences_deleted_remote",
    "planned_absences_last_sync",
  ];

  /// Makes [owner] ("user@school") the account the plans belong to. On a
  /// switch the plans of the account before are put aside, and those of
  /// [owner] come back — none yet: then the register's reminders bring them
  /// in on the next sync. Returns true when the account changed.
  static Future<bool> switchOwner(String owner) async {
    final prefs = await _prefs;
    final before = prefs.getString(_ownerKey);
    if (before == owner) return false;
    if (before == null) {
      // The first time (before 10.1.0 nobody kept track): what is there
      // belongs to the account logged in now.
      await prefs.setString(_ownerKey, owner);
      return false;
    }
    Future<void> move(String from, String to) async {
      final value = prefs.get(from);
      await prefs.remove(to);
      if (value is String) await prefs.setString(to, value);
      if (value is int) await prefs.setInt(to, value);
      if (value is List) {
        await prefs.setStringList(to, value.cast<String>());
      }
      await prefs.remove(from);
    }

    for (final key in _perAccount) {
      await move(key, "$key@$before");
      await move("$key@$owner", key);
    }
    await prefs.setString(_ownerKey, owner);
    await load();
    log("planned absences: switched from $before to $owner");
    return true;
  }

  static Future<PlannedAbsenceTiming> timing() async {
    final prefs = await _prefs;
    return PlannedAbsenceTiming(
      offsetMinutes: prefs.getInt(_offsetKey) ?? 2,
      randomMinutes: prefs.getInt(_randomKey) ?? 6,
    );
  }

  static Future<void> setTiming(PlannedAbsenceTiming timing) async {
    final prefs = await _prefs;
    await prefs.setInt(_offsetKey, timing.offsetMinutes.clamp(-120, 240));
    await prefs.setInt(_randomKey, timing.randomMinutes.clamp(0, 30));
  }

  /// The next moment something is due, for scheduling the next wake-up.
  static Future<DateTime?> nextSendAt() async {
    final pending = (await load()).where((a) => a.isPending);
    if (pending.isEmpty) return null;
    return pending.map((a) => a.nextTry).reduce((a, b) => a.isBefore(b) ? a : b);
  }

  /// Takes care of every plan that is due, through [post] (a logged in
  /// client: the app's wrapper or the background's RegisterApi).
  ///
  /// At the first lesson the teacher has often recorded the absence already,
  /// and an announcement for a lesson that has begun may be refused. So, per
  /// plan, with a fresh look at the register each time:
  ///  * lessons announced already, or recorded with a reason, are done;
  ///  * lessons recorded without a reason get the plan's reason and
  ///    signature, as "Entschuldigen" does;
  ///  * the lessons left are announced.
  /// Whatever does not work is tried again ten minutes later, until the day
  /// after the absence — absences recorded later are justified then.
  ///
  /// Returns the absences that are complete now.
  static Future<List<PlannedAbsence>> runDue(
    Future<dynamic> Function(String path, Map<String, Object?> args) post,
  ) async {
    final entered = <PlannedAbsence>[];
    final due = (await load()).where((a) => a.isDue).toList();
    if (due.isEmpty) return entered;
    for (final absence in due) {
      String? error;
      var complete = false;
      try {
        // Another device may have done it already (the plans travel through
        // the register, planned_absence_sync.dart): look first, every time.
        final dynamic registered =
            await post("api/student/dashboard/absences", const {});
        if (registered is! Map) {
          error = tr("Absenzen nicht lesbar");
        } else {
          final state = registerCoverage(registered, absence);
          for (final group in state.unjustified) {
            final dynamic r = await post(
                "api/student/dashboard/absence_reason",
                {"absenceGroup": justifiedGroup(group, absence)});
            final problem = _problem(r);
            if (problem == null) {
              state.covered.addAll(hoursOfGroup(group, absence));
              log("planned absence ${absence.id}: justified recorded lessons");
            } else {
              error = problem;
            }
          }
          final left = [
            for (var h = absence.fromHour; h <= absence.toHour; h++)
              if (!state.covered.contains(h)) h
          ];
          if (left.isNotEmpty) {
            final dynamic r = await post(
              futureAbsencePath,
              futureAbsenceRequest(
                startDate: absence.date,
                endDate: absence.date,
                startHour: left.first,
                endHour: left.last,
                reason: absence.reason,
                signature: absence.signature,
              ),
            );
            final problem = _problem(r);
            if (problem == null) {
              left.clear();
              log("planned absence ${absence.id}: announced");
            } else {
              error = problem;
            }
          }
          complete = left.isEmpty && error == null;
        }
      } catch (e) {
        error = e.toString();
      }
      final updated = absence.copyWith(
        status: complete
            ? PlannedAbsenceStatus.entered
            : PlannedAbsenceStatus.failed,
        attempts: absence.attempts + 1,
        lastAttempt: DateTime.now(),
        lastError: complete ? null : error ?? tr("keine Antwort"),
      );
      if (complete) await _dropRemote(post, absence);
      await replace(complete ? updated.copyWith(clearRemote: true) : updated);
      if (complete) entered.add(updated);
      log("planned absence ${absence.id}: "
          "${complete ? "complete" : "not yet: $error"}");
    }
    return entered;
  }
}

/// What went wrong according to the register's answer [response], or null.
String? _problem(dynamic response) {
  if (response == null || response == false) return tr("keine Antwort");
  if (response is Map) {
    final error = response["error"];
    if (error != null && error != false && error != "") {
      final message = response["message"];
      return message is String && message.isNotEmpty ? message : "$error";
    }
  }
  return null;
}

/// Entered: the invisible reminder has done its job, the other devices drop
/// the plan when it is gone.
Future<void> _dropRemote(
  Future<dynamic> Function(String path, Map<String, Object?> args) post,
  PlannedAbsence absence,
) async {
  final rid = absence.remoteId;
  if (rid == null) return;
  try {
    await post("api/student/dashboard/delete_reminder", {"id": rid});
  } catch (_) {}
}

/// What the answer of `api/student/dashboard/absences` already has of
/// [absence]: [covered] are its lessons that are announced or recorded with
/// a reason; [unjustified] the recorded groups touching it without one.
({Set<int> covered, List<Map<dynamic, dynamic>> unjustified}) registerCoverage(
    Map<dynamic, dynamic> registered, PlannedAbsence absence) {
  final covered = <int>{};
  final unjustified = <Map<dynamic, dynamic>>[];
  final day = absenceDate(absence.date);
  String dateOf(Object? v) {
    final s = "${v ?? ""}";
    return s.length >= 10 ? s.substring(0, 10) : s;
  }

  for (final dynamic f in registered["futureAbsences"] as List? ?? const []) {
    if (f is! Map) continue;
    final start = dateOf(f["startDate"]);
    final end = dateOf(f["endDate"] ?? f["startDate"]);
    if (start.isEmpty || day.compareTo(start) < 0 || day.compareTo(end) > 0) {
      continue;
    }
    final from = start == day ? int.tryParse("${f["startTime"]}") ?? 1 : 1;
    final to = end == day ? int.tryParse("${f["endTime"]}") ?? 99 : 99;
    for (var h = absence.fromHour; h <= absence.toHour; h++) {
      if (h >= from && h <= to) covered.add(h);
    }
  }
  for (final dynamic g in registered["absences"] as List? ?? const []) {
    if (g is! Map) continue;
    final hours = hoursOfGroup(g, absence);
    if (hours.isEmpty) continue;
    final reason = "${g["reason"] ?? ""}".trim();
    if (reason.isNotEmpty) {
      covered.addAll(hours);
    } else {
      unjustified.add(g);
    }
  }
  return (covered: covered, unjustified: unjustified);
}

/// The lessons of [absence] that the recorded [group] contains.
Set<int> hoursOfGroup(Map<dynamic, dynamic> group, PlannedAbsence absence) {
  final day = absenceDate(absence.date);
  return {
    for (final dynamic a in group["group"] as List? ?? const [])
      if (a is Map && "${a["date"]}".startsWith(day))
        if (int.tryParse("${a["hour"]}") case final int h
            when h >= absence.fromHour && h <= absence.toHour)
          h
  };
}

/// [group] handed back the way the register sent it, with the plan's reason
/// and signature — what "Entschuldigen" in the app sends.
Map<String, Object?> justifiedGroup(
        Map<dynamic, dynamic> group, PlannedAbsence absence) =>
    {
      ...group.cast<String, Object?>(),
      "reason": absence.reason,
      "reason_signature": absence.signature,
      "reason_timestamp": DateTime.now().toIso8601String(),
      "selfdecl_id": 0,
      "selfdecl_item": null,
      "selfdecl_input": "",
    };

String newPlannedAbsenceId() =>
    "${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 20)}";
