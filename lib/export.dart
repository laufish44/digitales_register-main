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

/// "Daten exportieren" (#38, after the export of Tobias Bucci's fork).
///
/// What the app has loaded, as tables: one CSV per table (several in a ZIP),
/// or all of them in one PDF. Nothing is fetched for it — what is not loaded
/// is not exported, and the page says so.
library;

import 'package:dr/i18n.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:dr/app_state.dart';
import 'package:dr/data.dart';
import 'package:dr/hidden_entries.dart' show isHideMarker;
import 'package:dr/reminder_kind.dart';
import 'package:dr/settings_sync.dart' show isSettingsSyncText;
import 'package:dr/ui/messages.dart' show plainTextOfMessage;
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

enum ExportCategory {
  grades,
  absences,
  agenda,
  messages,
  timetable;

  String get label => switch (this) {
        grades => tr("Noten"),
        absences => tr("Absenzen"),
        agenda => tr("Prüfungen und Hausaufgaben"),
        messages => tr("Mitteilungen"),
        timetable => tr("Stundenplan"),
      };

  String get fileStem => switch (this) {
        grades => "noten",
        absences => "absenzen",
        agenda => "pruefungen-hausaufgaben",
        messages => "mitteilungen",
        timetable => "stundenplan",
      };
}

enum ExportFormat { csv, pdf }

class ExportTable {
  ExportTable(this.category, this.header, this.rows);

  final ExportCategory category;
  final List<String> header;
  final List<List<String>> rows;
}

final _date = DateFormat("dd.MM.yyyy", dateLocale);
final _dateTime = DateFormat("dd.MM.yyyy HH:mm", dateLocale);

ExportTable exportTable(AppState state, ExportCategory category) {
  switch (category) {
    case ExportCategory.grades:
      final rows = <List<String>>[];
      for (final subject in state.gradesState.subjects) {
        for (final entry in subject.gradesAll.entries) {
          for (final grade in entry.value) {
            rows.add([
              subject.name,
              entry.key.name,
              _date.format(grade.date),
              grade.type,
              formatGradeFromInt(grade.grade),
              "${grade.weightPercentage} %",
            ]);
          }
        }
      }
      rows.sort((a, b) => a[0] == b[0] ? 0 : a[0].compareTo(b[0]));
      return ExportTable(
          category,
          [
            tr("Fach"),
            tr("Semester"),
            tr("Datum"),
            tr("Art"),
            tr("Note"),
            tr("Gewicht")
          ],
          rows);
    case ExportCategory.absences:
      final rows = <List<String>>[];
      for (final group in state.absencesState.absences) {
        for (final absence in group.absences) {
          rows.add([
            _date.format(absence.date),
            "${absence.hour}",
            "${absence.minutes}",
            switch (group.justified) {
              AbsenceJustified.justified => tr("entschuldigt"),
              AbsenceJustified.notJustified => tr("nicht entschuldigt"),
              AbsenceJustified.forSchool => tr("schulisch"),
              _ => tr("noch offen"),
            },
            group.reason ?? "",
          ]);
        }
      }
      return ExportTable(
          category,
          [tr("Datum"), tr("Stunde"), tr("Minuten"), tr("Status"), tr("Grund")],
          rows);
    case ExportCategory.agenda:
      final seen = <String>{};
      final rows = <List<String>>[];
      for (final day in state.dashboardState.allDays ?? const <Day>[]) {
        for (final hw in day.homework) {
          if (hw.deleted ||
              hw.type == HomeworkType.grade ||
              hw.type == HomeworkType.observation ||
              isHideMarker(hw) ||
              isSettingsSyncText(hw.subtitle)) {
            continue;
          }
          final kind = reminderKindOf(hw);
          final what = hw.warning
              ? tr("Prüfung")
              : hw.type == HomeworkType.homework
                  ? kind.label
                  : tr("Hausaufgabe");
          final text = hw.type == HomeworkType.homework
              ? stripReminderKind(hw.subtitle).split(" [#").first
              : hw.subtitle;
          final key = "${day.date}|${hw.title}|$text";
          if (!seen.add(key)) continue;
          rows.add(
              [_date.format(day.date), hw.label ?? "", what, hw.title, text]);
        }
      }
      return ExportTable(category,
          [tr("Datum"), tr("Fach"), tr("Art"), tr("Titel"), tr("Text")], rows);
    case ExportCategory.messages:
      return ExportTable(category, [
        tr("Gesendet"),
        tr("Von"),
        "An",
        tr("Betreff"),
        tr("Text"),
      ], [
        for (final m in state.messagesState.messages)
          [
            _dateTime.format(m.timeSent),
            m.fromName,
            m.recipientString,
            m.subject,
            plainTextOfMessage(m.text),
          ],
      ]);
    case ExportCategory.timetable:
      final days = state.calendarState.days.values.toList()
        ..sort((a, b) => a.date.compareTo(b.date));
      return ExportTable(category, [
        tr("Datum"),
        tr("Stunde"),
        tr("Fach"),
        tr("Lehrer"),
        tr("Raum"),
      ], [
        for (final day in days)
          for (final hour in day.hours)
            [
              _date.format(day.date),
              hour.fromHour == hour.toHour
                  ? "${hour.fromHour}"
                  : "${hour.fromHour}–${hour.toHour}",
              hour.subject,
              hour.teachers
                  .map((t) => "${t.firstName} ${t.lastName}")
                  .join(", "),
              hour.rooms.join(", "),
            ],
      ]);
  }
}

/// Semicolons, as Excel in German and Italian expects them; quoted when
/// needed; with a byte order mark so the umlauts survive.
String toCsv(ExportTable table) {
  String cell(String value) {
    final v = value.replaceAll("\r\n", "\n");
    return v.contains(RegExp(r'[;"\n]')) ? '"${v.replaceAll('"', '""')}"' : v;
  }

  final buffer = StringBuffer("﻿")..writeln(table.header.map(cell).join(";"));
  for (final row in table.rows) {
    buffer.writeln(row.map(cell).join(";"));
  }
  return buffer.toString();
}

/// The built-in PDF fonts know Latin-1 (plus a few) only.
String _pdfSafe(String text) => text
    .replaceAll("–", "-")
    .replaceAll("—", "-")
    .replaceAll("„", '"')
    .replaceAll("“", '"')
    .replaceAll("”", '"')
    .replaceAll("’", "'")
    .replaceAll("…", "...")
    .replaceAll(RegExp(r"[^\x09\x0A\x0D\x20-\x7E\xA0-\xFF€]"), "?");

Future<Uint8List> toPdf(List<ExportTable> tables, {required String who}) async {
  final doc = pw.Document(title: tr("Digitales Register"), author: who);
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.all(28),
      header: (context) => pw.Text(
        _pdfSafe(tr("Digitales Register · {0} · {1}",
            [who, _dateTime.format(DateTime.now())])),
        style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
      ),
      footer: (context) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text("${context.pageNumber} / ${context.pagesCount}",
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
      ),
      build: (context) => [
        for (final table in tables) ...[
          pw.Header(level: 1, text: _pdfSafe(table.category.label)),
          if (table.rows.isEmpty)
            pw.Text(_pdfSafe(tr("Keine Einträge geladen.")))
          else
            pw.TableHelper.fromTextArray(
              headers: table.header.map(_pdfSafe).toList(),
              data: [
                for (final row in table.rows)
                  [
                    for (final cell in row)
                      _pdfSafe(cell.length > 400
                          ? "${cell.substring(0, 400)}..."
                          : cell)
                  ],
              ],
              headerStyle:
                  pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
              cellStyle: const pw.TextStyle(fontSize: 7.5),
              headerDecoration:
                  const pw.BoxDecoration(color: PdfColors.grey300),
              cellPadding:
                  const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 2),
            ),
          pw.SizedBox(height: 16),
        ],
      ],
    ),
  );
  return doc.save();
}

/// Writes the export to a temporary file and returns its path and the name
/// to offer when saving.
Future<(String path, String name)> writeExport(
  AppState state,
  Set<ExportCategory> categories,
  ExportFormat format,
) async {
  final tables = [
    for (final c in ExportCategory.values)
      if (categories.contains(c)) exportTable(state, c),
  ];
  final stamp = DateFormat("yyyy-MM-dd").format(DateTime.now());
  final dir = await getTemporaryDirectory();
  late final String name;
  late final List<int> bytes;
  if (format == ExportFormat.pdf) {
    name = "digitales-register-$stamp.pdf";
    bytes = await toPdf(tables,
        who: state.config?.fullName ?? state.loginState.username ?? "");
  } else if (tables.length == 1) {
    name = "${tables.single.category.fileStem}-$stamp.csv";
    bytes = utf8.encode(toCsv(tables.single));
  } else {
    name = "digitales-register-$stamp.zip";
    final archive = Archive();
    for (final table in tables) {
      final data = utf8.encode(toCsv(table));
      archive.addFile(
          ArchiveFile("${table.category.fileStem}.csv", data.length, data));
    }
    bytes = ZipEncoder().encode(archive)!;
  }
  final file = File("${dir.path}${Platform.pathSeparator}$name");
  await file.writeAsBytes(bytes, flush: true);
  return (file.path, name);
}

/// How many rows each category would have, for the page's checkboxes.
Map<ExportCategory, int> exportCounts(AppState state) => {
      for (final c in ExportCategory.values)
        c: exportTable(state, c).rows.length,
    };
