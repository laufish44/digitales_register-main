// Copyright (C) 2021 Michael Debertol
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

import 'package:built_collection/built_collection.dart';
import 'package:built_redux/built_redux.dart';
import 'package:collection/collection.dart';

import 'package:dr/actions/calendar_actions.dart';
import 'package:dr/app_state.dart';
import 'package:dr/data.dart';
import 'package:dr/reducer/dashboard.dart' show parseGradeGroupSubmission;
import 'package:dr/school_year.dart' show extraSchoolDay;
import 'package:dr/utc_date_time.dart';
import 'package:dr/util.dart';

final calendarReducerBuilder = NestedReducerBuilder<AppState, AppStateBuilder,
    CalendarState, CalendarStateBuilder>(
  (s) => s.calendarState,
  (b) => b.calendarState,
)
  ..add(CalendarActionsNames.loaded, _loaded)
  ..add(CalendarActionsNames.setCurrentMonday, _currentMonday)
  ..add(CalendarActionsNames.select, _selectedDay)
  ..add(CalendarActionsNames.onDownloadFile, _downloadFile)
  ..add(CalendarActionsNames.fileAvailable, _fileAvailable);

void _loaded(CalendarState state, Action<Map<String, dynamic>> action,
    CalendarStateBuilder builder) {
  final t = action.payload.map(
    (k, dynamic e) {
      final date = UtcDateTime.parse(k);
      return MapEntry(
        date,
        tryParse<CalendarDayBuilder, dynamic>(
          e,
          (dynamic e) => _parseCalendarDay(
            calendarDayEntries(e),
            date,
            state.days[date],
          ),
        ).build(),
      );
    },
  );
  _dropStaleDays(t.keys, builder);
  builder.days.addAll(t);
  _fillExtraSchoolDays(t.keys, builder);
}

/// The register's answer is the whole week: a day of a loaded week that is
/// not in it does not exist (any more). Without this, weekend days kept from
/// earlier versions stayed forever and every week showed a free Saturday.
void _dropStaleDays(
    Iterable<UtcDateTime> loaded, CalendarStateBuilder builder) {
  if (loaded.isEmpty) return;
  // Not toMonday: that one counts the weekend to the coming week.
  UtcDateTime weekOf(UtcDateTime d) =>
      _dayOnly(d).subtract(Duration(days: d.weekday - 1));
  final keep = {for (final date in loaded) _dayOnly(date)};
  final weeks = {for (final date in keep) weekOf(date)};
  builder.days.removeWhere((key, day) {
    final date = _dayOnly(day.date);
    return weeks.contains(weekOf(date)) &&
        !keep.contains(date) &&
        extraSchoolDay(date) == null;
  });
}

/// An extra school day (the Saturday 28 November 2026) the register has no
/// lessons for gets those of another weekday of the same week — the school
/// says which, and up to which lesson. Lessons the register does enter for it
/// later win: the next load replaces the copy.
void _fillExtraSchoolDays(
    Iterable<UtcDateTime> loaded, CalendarStateBuilder builder) {
  final weeks = {for (final date in loaded) toMonday(_dayOnly(date))};
  for (final monday in weeks) {
    for (var i = 0; i < 7; i++) {
      final date = monday.add(Duration(days: i));
      final extra = extraSchoolDay(date);
      final of = extra?.timetableOf;
      if (extra == null || of == null) continue;
      final existing = _findDay(builder, date);
      if (existing != null &&
          existing.hours.isNotEmpty &&
          existing.derivedFrom == null) {
        continue;
      }
      final reference = _findDay(builder, monday.add(Duration(days: of - 1)));
      if (reference == null || reference.hours.isEmpty) continue;
      final shift = date.difference(_dayOnly(reference.date));
      final last = extra.lastHour ?? 99;
      final hours = <CalendarHour>[
        for (final hour in reference.hours)
          if (hour.fromHour <= last)
            hour.rebuild((b) {
              final toHour = hour.toHour > last ? last : hour.toHour;
              final spans = hour.timeSpans
                  .take(toHour - hour.fromHour + 1)
                  .map((s) => s.rebuild((t) => t
                    ..from = s.from.add(shift)
                    ..to = s.to.add(shift)));
              b
                ..toHour = toHour
                ..timeSpans = ListBuilder(spans)
                // Tests, homework and lesson notes belong to the original day.
                ..homeworkExams = ListBuilder<HomeworkExam>()
                ..lessonContents = ListBuilder<LessonContent>();
            }),
      ];
      builder.days[existing?.date ?? date] = CalendarDay((b) => b
        ..date = existing?.date ?? date
        ..lastFetched = reference.lastFetched
        ..hours = ListBuilder(hours)
        ..derivedFrom = extra.timetableLabel);
    }
  }
}

UtcDateTime _dayOnly(UtcDateTime d) => UtcDateTime(d.year, d.month, d.day);

CalendarDay? _findDay(CalendarStateBuilder builder, UtcDateTime date) {
  for (final day in builder.days.build().values) {
    if (_dayOnly(day.date) == date) return day;
  }
  return null;
}

/// One answer of `api/calendar/student` on its own, outside the store — for
/// the evening summary and the tests.
CalendarState parseCalendarResponse(Map<String, dynamic> response) {
  final builder = CalendarStateBuilder();
  _loaded(
    CalendarState(),
    Action<Map<String, dynamic>>(CalendarActionsNames.loaded.name, response),
    builder,
  );
  return builder.build();
}

void _currentMonday(CalendarState state, Action<UtcDateTime> action,
    CalendarStateBuilder builder) {
  builder.currentMonday = action.payload;
}

void _selectedDay(CalendarState state, Action<CalendarSelection?> action,
    CalendarStateBuilder builder) {
  builder.selection = action.payload?.toBuilder();
}

/// Every entry of a day of `api/calendar/student` (#43, from the fork by
/// Tobias Bucci).
///
/// The register nests a day as `group → column → hour → entry`. A plain day
/// has one group with one column, but when lessons run in parallel the day is
/// split into several groups and columns. Only the first one used to be read,
/// so parallel lessons and everything after them could go missing.
List<Map> calendarDayEntries(dynamic day) {
  final entries = <Map>[];
  void collect(dynamic node, int depth) {
    if (node == null) return;
    // An empty group or column arrives as an empty JSON array.
    if (node is List) {
      if (depth >= 3) return;
      for (final dynamic value in node) {
        collect(value, depth + 1);
      }
      return;
    }
    final map = getMap(node)!;
    if (map.containsKey("isLesson") || depth == 3) {
      entries.add(map);
      return;
    }
    if (depth >= 3) return;
    for (final dynamic value in map.values) {
      collect(value, depth + 1);
    }
  }

  collect(day, 0);
  return entries;
}

/// The same lesson can be listed in more than one column.
String _lessonIdentity(Map entry) {
  final lesson = getMap(entry["lesson"]) ?? const <dynamic, dynamic>{};
  final id = lesson["id"];
  if (id != null) return "id:$id|${entry["hour"]}";
  return "${entry["hour"]}|${lesson["toHour"]}|"
      "${getMap(lesson["subject"])?["name"]}";
}

CalendarDayBuilder _parseCalendarDay(
  List<Map> entries,
  UtcDateTime date,
  CalendarDay? oldDay,
) {
  final seen = <String>{};
  return CalendarDayBuilder()
    ..lastFetched = UtcDateTime.now()
    ..date = date
    ..hours = ListBuilder(
      (entries.toList()
            ..removeWhere((Map e) =>
                e["isLesson"] == 0 ||
                e["lesson"] == null ||
                !seen.add(_lessonIdentity(e)))
            ..sort((Map a, Map b) {
              final byHour =
                  (getInt(a["hour"]) ?? 0).compareTo(getInt(b["hour"]) ?? 0);
              if (byHour != 0) return byHour;
              return (getInt(getMap(a["lesson"])?["toHour"]) ?? 0)
                  .compareTo(getInt(getMap(b["lesson"])?["toHour"]) ?? 0);
            }))
          .map<CalendarHour>(
        (dynamic h) => tryParse(
          getMap(h)!,
          (Map map) => _parseHour(
            map,
            date,
            oldDay,
          ),
        ).build(),
      ),
    );
}

CalendarHourBuilder _parseHour(
  Map hour,
  UtcDateTime date,
  CalendarDay? oldDay,
) {
  final lesson = getMap(hour["lesson"])!;
  final timeSpans = ListBuilder<TimeSpan>();
  for (final linkedLesson in <dynamic>[
    lesson,
    ...getList(lesson["linkedHours"]) ?? <dynamic>[],
  ]) {
    final date = tryParse(
      getString(linkedLesson["date"])!,
      (String s) => UtcDateTime.parse(s),
    );
    UtcDateTime parseTime(UtcDateTime date, Map timeObject) {
      final h = getInt(timeObject["h"])!;
      final m = getInt(timeObject["m"])!;
      return UtcDateTime(date.year, date.month, date.day, h, m);
    }

    final from = parseTime(date, getMap(linkedLesson["timeStartObject"])!);
    final to = parseTime(date, getMap(linkedLesson["timeEndObject"])!);

    timeSpans.add(
      TimeSpan(
        (b) => b
          ..from = from
          ..to = to,
      ),
    );
  }

  final fromHour = getInt(lesson["hour"])!;
  final toHour = getInt(lesson["toHour"])!;

  final oldHour = oldDay?.hours.firstWhereOrNull(
    (hour) =>
        (hour.fromHour <= fromHour && hour.toHour >= toHour) ||
        (hour.fromHour >= fromHour && hour.toHour <= toHour),
  );

  return CalendarHourBuilder()
    ..fromHour = fromHour
    ..toHour = toHour
    ..timeSpans = timeSpans
    ..rooms = ListBuilder(
      getList(lesson["rooms"])!.map<String>((dynamic r) => r["name"] as String),
    )
    ..subject = getString(lesson["subject"]["name"])
    ..teachers = ListBuilder(
      getList(lesson["teachers"])!.map<Teacher>(
        (dynamic r) => Teacher((b) => b
          ..firstName = getString(r["firstName"])
          ..lastName = getString(r["lastName"])),
      ),
    )
    ..homeworkExams = ListBuilder(
      (lesson["homeworkExams"] as List).map<HomeworkExam>(
          (dynamic e) => tryParse(getMap(e)!, _parseHomeworkExam)),
    )
    ..lessonContents = ListBuilder(
      (lesson["lessonContents"] as List).map<LessonContent>(
        (dynamic e) => tryParse(
          getMap(e)!,
          (Map map) => _parseLessonContent(
            map,
            date,
            oldHour,
          ),
        ),
      ),
    );
}

HomeworkExam _parseHomeworkExam(Map homeworkExam) {
  return HomeworkExam((b) => b
    ..deadline = UtcDateTime.parse(getString(homeworkExam["deadline"])!)
    ..hasGradeGroupSubmissions =
        getBool(homeworkExam["hasGradeGroupSubmissions"])
    ..hasGrades = getBool(homeworkExam["hasGrades"])
    ..warning = homeworkExam["homework"] == 0
    ..homework = homeworkExam["homework"] != 0
    ..id = getInt(homeworkExam["id"])
    ..name = getString(homeworkExam["name"])
    ..online = homeworkExam["online"] != 0
    ..typeId = getInt(homeworkExam["typeId"])
    ..typeName = getString(homeworkExam["typeName"])
    ..submissions = ListBuilder(
      (getList(homeworkExam["gradeGroupSubmissions"]) ?? const <dynamic>[])
          .map((dynamic s) => tryParse(getMap(s)!, parseGradeGroupSubmission))
          .whereType<GradeGroupSubmission>(),
    ));
}

LessonContent _parseLessonContent(
    Map lessonContent, UtcDateTime date, CalendarHour? oldHour) {
  return LessonContent(
    (b) => b
      ..name = getString(lessonContent["name"])
      ..typeName = getString(lessonContent["typeName"])
      ..submissions = tryParse(
          getList(lessonContent["lessonContentSubmissions"]), (List? input) {
        return input
            ?.map(
              (dynamic submission) => _parseLessonContentSubmission(
                getMap(submission)!,
                date,
                oldHour,
              ),
            )
            .whereType<LessonContentSubmission>()
            .toBuiltList()
            .toBuilder();
      }),
  );
}

LessonContentSubmission? _parseLessonContentSubmission(
  Map submission,
  UtcDateTime date,
  CalendarHour? oldHour,
) {
  final type = getString(submission["type"]);
  if (type != "file" && type != "text" && type != "link") {
    return null;
  }
  final title = getString(submission["title"]);
  final originalName = getString(submission["originalName"]) ?? title ?? "";
  final id = getString(submission["id"]);
  final fileAvailable = oldHour?.lessonContents.any((content) =>
          content.submissions.any((submission) =>
              submission.originalName == originalName &&
              submission.id == id &&
              submission.fileAvailable)) ??
      false;

  return LessonContentSubmission(
    (b) => b
      ..type = type
      ..originalName = originalName
      ..title = title
      ..text = getString(submission["text"])
      ..link = getString(submission["link"])
      ..id = id
      ..lessonContentId = getString(submission["lessonContentId"])
      ..date = date
      ..fileAvailable = fileAvailable,
  );
}

void _downloadFile(CalendarState state, Action<LessonContentSubmission> action,
    CalendarStateBuilder builder) {
  builder.days[action.payload.date] =
      builder.days[action.payload.date]!.rebuild(
    (b) => b
      ..hours = ListBuilder(
        <CalendarHour>[
          for (final hour in b.hours.build())
            hour.rebuild(
              (b) => b
                ..lessonContents = ListBuilder(
                  <LessonContent>[
                    for (final lessonContent in b.lessonContents.build())
                      lessonContent.rebuild(
                        (b) => b
                          ..submissions = ListBuilder(
                            <LessonContentSubmission>[
                              for (final submission in b.submissions.build())
                                if (submission.originalName ==
                                    action.payload.originalName)
                                  submission.rebuild(
                                    (b) => b..downloading = true,
                                  )
                                else
                                  submission
                            ],
                          ),
                      )
                  ],
                ),
            )
        ],
      ),
  );
}

void _fileAvailable(CalendarState state, Action<LessonContentSubmission> action,
    CalendarStateBuilder builder) {
  builder.days[action.payload.date] =
      builder.days[action.payload.date]!.rebuild(
    (b) => b
      ..hours = ListBuilder(
        <CalendarHour>[
          for (final hour in b.hours.build())
            hour.rebuild(
              (b) => b
                ..lessonContents = ListBuilder(
                  <LessonContent>[
                    for (final lessonContent in b.lessonContents.build())
                      lessonContent.rebuild(
                        (b) => b
                          ..submissions = ListBuilder(
                            <LessonContentSubmission>[
                              for (final submission in b.submissions.build())
                                if (submission.originalName ==
                                    action.payload.originalName)
                                  submission.rebuild(
                                    (b) => b
                                      ..downloading = false
                                      ..fileAvailable =
                                          action.payload.fileAvailable,
                                  )
                                else
                                  submission
                            ],
                          ),
                      )
                  ],
                ),
            )
        ],
      ),
  );
}
