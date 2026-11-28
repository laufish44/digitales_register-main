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
/// The plans stay on this device on purpose: they are not part of the
/// settings that travel through the register (settings_sync.dart). The
/// background isolates have no store, so everything lives in
/// shared_preferences as JSON.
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

  bool get isDue =>
      autoEnter &&
      status != PlannedAbsenceStatus.entered &&
      attempts < maxAttempts &&
      !DateTime.now().isBefore(sendAt) &&
      (lastAttempt == null ||
          DateTime.now().difference(lastAttempt!) >=
              const Duration(minutes: 5));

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

  static const maxAttempts = 6;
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
    final pending = (await load()).where((a) =>
        a.autoEnter &&
        a.status != PlannedAbsenceStatus.entered &&
        a.attempts < PlannedAbsence.maxAttempts);
    if (pending.isEmpty) return null;
    return pending.map((a) => a.sendAt).reduce((a, b) => a.isBefore(b) ? a : b);
  }

  /// Sends every announcement that is due, through [post] (a logged in
  /// client: the app's wrapper or the background's RegisterApi).
  ///
  /// Returns the absences that were entered now.
  static Future<List<PlannedAbsence>> runDue(
    Future<dynamic> Function(String path, Map<String, Object?> args) post,
  ) async {
    final entered = <PlannedAbsence>[];
    final due = (await load()).where((a) => a.isDue).toList();
    if (due.isEmpty) return entered;
    // Another device may have entered it already (the plans travel through
    // the register, planned_absence_sync.dart): look before sending.
    dynamic registered;
    try {
      registered = await post("api/student/dashboard/absences", const {});
    } catch (_) {}
    for (final absence in due) {
      if (alreadyInRegister(registered, absence)) {
        final done = absence.copyWith(
            status: PlannedAbsenceStatus.entered, clearRemote: true);
        await _dropRemote(post, absence);
        await replace(done);
        log("planned absence ${absence.id}: already in the register");
        continue;
      }
      dynamic response;
      String? error;
      try {
        response = await post(
          futureAbsencePath,
          futureAbsenceRequest(
            startDate: absence.date,
            endDate: absence.date,
            startHour: absence.fromHour,
            endHour: absence.toHour,
            reason: absence.reason,
            signature: absence.signature,
          ),
        );
      } catch (e) {
        error = e.toString();
      }
      final map = response is Map ? response : null;
      final serverError = map?["error"];
      final ok = error == null &&
          response != null &&
          response != false &&
          (serverError == null || serverError == false || serverError == "");
      final updated = absence.copyWith(
        status: ok ? PlannedAbsenceStatus.entered : PlannedAbsenceStatus.failed,
        attempts: absence.attempts + 1,
        lastAttempt: DateTime.now(),
        lastError: ok
            ? null
            : (error ?? serverError?.toString() ?? tr("keine Antwort")),
      );
      if (ok) await _dropRemote(post, absence);
      await replace(ok ? updated.copyWith(clearRemote: true) : updated);
      if (ok) entered.add(updated);
      log("planned absence ${absence.id}: ${ok ? "entered" : "failed"}");
    }
    return entered;
  }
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

/// Whether the answer of `api/student/dashboard/absences` already has
/// [absence]: an announcement covering one of its lessons, or a recorded
/// absence in one of them.
bool alreadyInRegister(dynamic registered, PlannedAbsence absence) {
  if (registered is! Map) return false;
  final day = absenceDate(absence.date);
  bool overlaps(int? from, int? to) =>
      from != null &&
      to != null &&
      from <= absence.toHour &&
      to >= absence.fromHour;
  for (final dynamic f in registered["futureAbsences"] as List? ?? const []) {
    if (f is! Map) continue;
    final start = "${f["startDate"]}".substring(0, 10);
    final end = "${f["endDate"] ?? f["startDate"]}".substring(0, 10);
    if (day.compareTo(start) < 0 || day.compareTo(end) > 0) continue;
    final from = start == day ? int.tryParse("${f["startTime"]}") : 1;
    final to = end == day ? int.tryParse("${f["endTime"]}") : 99;
    if (overlaps(from, to)) return true;
  }
  for (final dynamic g in registered["absences"] as List? ?? const []) {
    if (g is! Map) continue;
    for (final dynamic a
        in g["group"] as List? ?? g["absences"] as List? ?? const []) {
      if (a is! Map) continue;
      final date = "${a["date"]}";
      final hour = int.tryParse("${a["hour"]}");
      if (date.startsWith(day) && overlaps(hour, hour)) return true;
    }
  }
  return false;
}

String newPlannedAbsenceId() =>
    "${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 20)}";
