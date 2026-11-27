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

/// Notes on lessons and subjects (#29), shown in the calendar only.
///
/// Two kinds:
///  * recurring — "Mathe: prüft jeden Dienstag": every lesson of a subject,
///    optionally only on one weekday;
///  * once — "in 2 Stunden Vortrag in der Aula": one day, optionally one
///    lesson of it.
///
/// They are part of the settings (as JSON strings, `SettingsState.lessonNotes`)
/// and so travel to the user's other devices like every other setting.
library;

import 'package:dr/i18n.dart';
import 'dart:convert';
import 'dart:math';

import 'package:built_collection/built_collection.dart';
import 'package:dr/utc_date_time.dart';

class LessonNote {
  const LessonNote({
    required this.id,
    required this.text,
    this.subject,
    this.weekday,
    this.date,
    this.hour,
  });

  final String id;
  final String text;

  /// Recurring notes: the subject, as the calendar names it.
  final String? subject;

  /// Recurring notes: only on this weekday (1 = Monday); null for every day.
  final int? weekday;

  /// One-off notes: the day.
  final UtcDateTime? date;

  /// One-off notes: the lesson; null for the whole day.
  final int? hour;

  bool get recurring => date == null;

  /// Whether this note belongs to the lesson of [subject] at [hour] on [day].
  bool appliesTo({
    required UtcDateTime day,
    required int fromHour,
    required int toHour,
    required String subject,
  }) {
    if (recurring) {
      if (this.subject == null ||
          this.subject!.toLowerCase() != subject.toLowerCase()) {
        return false;
      }
      return weekday == null || weekday == day.weekday;
    }
    final d = date!;
    if (d.year != day.year || d.month != day.month || d.day != day.day) {
      return false;
    }
    return hour == null || (hour! >= fromHour && hour! <= toHour);
  }

  /// One-off notes for the whole of [day].
  bool isDayNote(UtcDateTime day) {
    final d = date;
    return d != null &&
        hour == null &&
        d.year == day.year &&
        d.month == day.month &&
        d.day == day.day;
  }

  static Map<int, String> get weekdayNames =>
      {for (final e in _weekdayNamesDe.entries) e.key: tr(e.value)};

  static const _weekdayNamesDe = {
    1: "Montag",
    2: "Dienstag",
    3: "Mittwoch",
    4: "Donnerstag",
    5: "Freitag",
    6: "Samstag",
    7: "Sonntag",
  };

  /// "Jede Mathematik-Stunde am Dienstag", "Nur am 28.11.", …
  String get scopeLabel {
    if (recurring) {
      final day = weekday == null ? "" : " am ${weekdayNames[weekday]}";
      return tr("Jede {0}-Stunde{1}", [subject, day]);
    }
    final d = date!;
    final when = "${d.day}.${d.month}.";
    return hour == null
        ? tr("Nur am {0}", [when])
        : tr("Nur am {0}, {1}. Stunde", [when, hour]);
  }

  Map<String, Object?> toJson() => {
        "id": id,
        "t": text,
        if (subject != null) "s": subject,
        if (weekday != null) "w": weekday,
        if (date != null)
          "d": "${date!.year}-${date!.month.toString().padLeft(2, "0")}-"
              "${date!.day.toString().padLeft(2, "0")}",
        if (hour != null) "h": hour,
      };

  String encode() => jsonEncode(toJson());

  static LessonNote? decode(String raw) {
    try {
      final json = jsonDecode(raw);
      if (json is! Map) return null;
      final d =
          json["d"] is String ? DateTime.tryParse(json["d"] as String) : null;
      return LessonNote(
        id: json["id"] as String,
        text: json["t"] as String? ?? "",
        subject: json["s"] as String?,
        weekday: json["w"] as int?,
        date: d == null ? null : UtcDateTime(d.year, d.month, d.day),
        hour: json["h"] as int?,
      );
    } catch (_) {
      return null;
    }
  }

  static String newId() =>
      "${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}"
      "${Random().nextInt(1 << 16).toRadixString(36)}";
}

List<LessonNote> decodeLessonNotes(Iterable<String> raw) =>
    raw.map(LessonNote.decode).whereType<LessonNote>().toList();

/// [notes] without the one-off notes older than a week, which are of no use
/// any more and would only make the synced settings bigger.
BuiltList<String> encodeLessonNotes(Iterable<LessonNote> notes) {
  final cutoff = UtcDateTime.now().subtract(const Duration(days: 7));
  return BuiltList(notes
      .where((n) => n.recurring || !n.date!.isBefore(cutoff))
      .map((n) => n.encode()));
}
