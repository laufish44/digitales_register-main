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

/// What one's own entry on the register page is (#32).
///
/// The register knows a single kind of own entry, the "Erinnerung". The app
/// tells three apart, by a short marker at the start of the text:
///
///  * no marker — a homework, as every entry written before 10.0.0;
///  * `#dr-memo ` — a reminder: shown smaller, and counted nowhere ("Demnächst",
///    the week's progress, the widgets, the evening summary);
///  * `#dr-test ` — a test the teacher did not enter: red like the register's
///    own tests, and counted as one everywhere.
///
/// The marker costs 9 of the register's 210 characters. On the website it
/// shows as part of the text.
library;

import 'package:dr/i18n.dart';
import 'package:dr/data.dart';

enum ReminderKind {
  homework,
  memo,
  test;

  String get label => switch (this) {
        homework => tr("Hausaufgabe"),
        memo => tr("Erinnerung"),
        test => tr("Prüfung"),
      };

  String get marker => switch (this) {
        homework => "",
        memo => "#dr-memo ",
        test => "#dr-test ",
      };
}

/// The kind the text of an own entry stands for.
ReminderKind reminderKindOfText(String? text) {
  if (text == null) return ReminderKind.homework;
  if (text.startsWith(ReminderKind.memo.marker)) return ReminderKind.memo;
  if (text.startsWith(ReminderKind.test.marker)) return ReminderKind.test;
  return ReminderKind.homework;
}

/// The kind of [entry]; whatever the teacher entered is a homework here.
ReminderKind reminderKindOf(Homework entry) =>
    entry.type == HomeworkType.homework
        ? reminderKindOfText(entry.subtitle)
        : ReminderKind.homework;

/// [text] without its marker.
String stripReminderKind(String text) {
  final kind = reminderKindOfText(text);
  return kind == ReminderKind.homework
      ? text
      : text.substring(kind.marker.length);
}

/// [text] as it is stored for [kind].
String withReminderKind(String text, ReminderKind kind) =>
    "${kind.marker}${stripReminderKind(text.trim())}";
