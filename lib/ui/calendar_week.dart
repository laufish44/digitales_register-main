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

import 'package:dr/i18n.dart';
import 'package:built_collection/built_collection.dart';
import 'package:dr/app_state.dart';
import 'package:dr/container/calendar_week_container.dart';
import 'package:dr/data.dart';
import 'package:dr/lesson_notes.dart';
import 'package:dr/main.dart';
import 'package:dr/planned_absences.dart';
import 'package:dr/school_time.dart';
import 'package:dr/stats.dart' show AbsenceMark;
import 'package:dr/ui/planned_absences_page.dart' show plannedAbsenceColor;
import 'package:dr/school_year.dart'
    show ExtraSchoolDay, calculateEaster, extraSchoolDay;
import 'package:dr/ui/last_fetched_overlay.dart';
import 'package:dr/ui/no_internet.dart';
import 'package:dr/utc_date_time.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:intl/intl.dart';

const holidayIconSize = 65.0;

class CalendarWeek extends StatelessWidget {
  final CalendarWeekViewModel vm;

  const CalendarWeek({
    super.key,
    required this.vm,
  });

  @override
  Widget build(BuildContext context) {
    final latestHour =
        vm.days.fold<int>(0, (a, b) => a < b.toHour ? b.toHour : a);
    return vm.days.isEmpty
        ? vm.noInternet
            ? const NoInternet()
            : const Center(
                child: CircularProgressIndicator(),
              )
        : LastFetchedOverlay(
            lastFetched: vm.days.first.lastFetched,
            noInternet: vm.noInternet,
            // Ticks every minute, so lessons grey out as they end (#21).
            child: ValueListenableBuilder<List<PlannedAbsence>>(
              valueListenable: PlannedAbsenceStore.current,
              builder: (context, planned, _) => SchoolClock(
                interval: const Duration(minutes: 1),
                builder: (context, now) {
                  final notes = decodeLessonNotes(vm.lessonNotes);
                  return Column(
                    children: <Widget>[
                      Expanded(
                        child: Row(
                          children: vm.days
                              .map(
                                (d) => Expanded(
                                  child: CalendarDayWidget(
                                    calendarDay: d,
                                    now: now,
                                    lessonTimes: vm.lessonTimes.toList(),
                                    max: latestHour,
                                    subjectNicks: vm.subjectNicks,
                                    isSelected: vm.selection?.date == d.date,
                                    selectedHour: vm.selection?.date == d.date
                                        ? vm.selection?.hour
                                        : null,
                                    colorBackground: vm.colorBackground,
                                    subjectThemes: vm.subjectThemes,
                                    absenceMarks: vm.absenceMarks.toMap(),
                                    notes: notes,
                                    planned: vm.showPlannedAbsences
                                        ? planned
                                            .where((p) => p.isOn(d.date))
                                            .toList()
                                        : const [],
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          );
  }
}

/// The colour of a lesson's absence mark in the week (#30).
Color? absenceMarkColor(AbsenceMark mark) => switch (mark) {
      AbsenceMark.none => null,
      // Announced in advance counts as justified (#30).
      AbsenceMark.announced => Colors.green.shade600,
      AbsenceMark.justified => Colors.green.shade600,
      AbsenceMark.pending => Colors.orange.shade700,
      AbsenceMark.notJustified => Colors.red.shade600,
    };

class _HoursChunk extends StatelessWidget {
  final BuiltMap<String, String> subjectNicks;
  final List<CalendarHour> hours;
  final CalendarDay day;
  final int? selectedHour;
  final bool isSelected;
  final bool colorBackground;
  final BuiltMap<String, SubjectTheme> subjectThemes;
  final UtcDateTime now;
  final List<LessonTime> lessonTimes;
  final Map<String, int> absenceMarks;
  final List<LessonNote> notes;
  final List<PlannedAbsence> planned;

  const _HoursChunk({
    required this.now,
    required this.lessonTimes,
    required this.absenceMarks,
    required this.notes,
    required this.planned,
    required this.subjectNicks,
    required this.hours,
    required this.day,
    required this.selectedHour,
    required this.isSelected,
    required this.colorBackground,
    required this.subjectThemes,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        Card(
          shape: RoundedRectangleBorder(
            side: BorderSide(
              color: isSelected
                  ? Theme.of(context).colorScheme.secondary
                  : Colors.grey,
              width: 0.75,
            ),
            borderRadius: BorderRadius.circular(8),
          ),
          color: Theme.of(context).scaffoldBackgroundColor,
          elevation: 0,
          child: Container(),
        ),
        Card(
          color: Colors.transparent,
          elevation: 0,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            children: List.generate(
              hours.length * 2 - 1,
              (n) => n.isEven
                  ? HourWidget(
                      hour: hours[n ~/ 2],
                      subjectNicks: subjectNicks,
                      day: day,
                      isSelected: selectedHour == hours[n ~/ 2].fromHour,
                      isOver: lessonIsOver(
                          day.date, hours[n ~/ 2], lessonTimes, now),
                      absenceMark: AbsenceMark.values[absenceMarks[
                              absenceKey(day.date, hours[n ~/ 2].fromHour)] ??
                          0],
                      planned: planned.any((p) =>
                          p.fromHour <= hours[n ~/ 2].toHour &&
                          p.toHour >= hours[n ~/ 2].fromHour),
                      hasNote: notes.any((note) =>
                          note.appliesTo(
                            day: day.date,
                            fromHour: hours[n ~/ 2].fromHour,
                            toHour: hours[n ~/ 2].toHour,
                            subject: hours[n ~/ 2].subject,
                          ) &&
                          !note.isDayNote(day.date)),
                      backgroundColor: colorBackground
                          ? Color(subjectThemes[hours[n ~/ 2].subject]!.color)
                              .withOpacity(0.25)
                          : Colors.transparent,
                      selectedBackgroundColor: colorBackground
                          ? Color(subjectThemes[hours[n ~/ 2].subject]!.color)
                              .withOpacity(0.5)
                          : Theme.of(context)
                              .colorScheme
                              .secondary
                              .withAlpha(35),
                    )
                  : const Divider(
                      height: 0,
                    ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The last hour a run of lessons covers; with parallel lessons (#43) that is
/// not always the last lesson's.
int _lastHour(List<CalendarHour> hours) =>
    hours.fold(0, (end, h) => h.toHour > end ? h.toHour : end);

class CalendarDayWidget extends StatelessWidget {
  final int max;
  final CalendarDay calendarDay;
  final BuiltMap<String, String> subjectNicks;
  final bool isSelected;
  final int? selectedHour;
  final bool colorBackground;
  final BuiltMap<String, SubjectTheme> subjectThemes;

  /// School time, for greying out lessons that are over.
  final UtcDateTime now;
  final List<LessonTime> lessonTimes;

  /// See [CalendarWeekViewModel.absenceMarks].
  final Map<String, int> absenceMarks;
  final List<LessonNote> notes;

  /// The planned absences of this day.
  final List<PlannedAbsence> planned;

  const CalendarDayWidget({
    super.key,
    required this.now,
    this.lessonTimes = const [],
    this.absenceMarks = const {},
    this.notes = const [],
    this.planned = const [],
    required this.max,
    required this.calendarDay,
    required this.subjectNicks,
    required this.isSelected,
    required this.selectedHour,
    required this.colorBackground,
    required this.subjectThemes,
  });
  @override
  Widget build(BuildContext context) {
    final chunks = <List<CalendarHour>>[];
    for (final hour in calendarDay.hours) {
      if (chunks.isEmpty) {
        chunks.add([hour]);
      } else {
        final last = chunks.last;
        if (_lastHour(last) + 1 < hour.fromHour) {
          chunks.add([hour]);
        } else {
          last.add(hour);
        }
      }
    }
    final extra = extraSchoolDay(calendarDay.date);
    final extraColor = Colors.orange.shade700;
    final isToday = calendarDay.date.year == now.year &&
        calendarDay.date.month == now.month &&
        calendarDay.date.day == now.day;
    final accent = Theme.of(context).colorScheme.secondary;
    final column = Column(
      children: <Widget>[
        if (isToday)
          // A filled pill for today's name and date, so the glow has a
          // centre (#36).
          Container(
            margin: const EdgeInsets.only(top: 2, bottom: 1),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
            decoration: BoxDecoration(
              color: accent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              tr("{0} · Heute",
                  [DateFormat("E", dateLocale).format(calendarDay.date)]),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: ThemeData.estimateBrightnessForColor(accent) ==
                        Brightness.dark
                    ? Colors.white
                    : Colors.black,
                fontWeight: FontWeight.bold,
              ),
            ),
          )
        else
          Text(
            DateFormat("E", dateLocale).format(calendarDay.date),
            style: extra == null
                ? null
                : TextStyle(color: extraColor, fontWeight: FontWeight.bold),
          ),
        if (extra == null)
          Text(
            DateFormat("dd.MM", dateLocale).format(calendarDay.date),
            style: DefaultTextStyle.of(context).style.copyWith(
                  fontSize: 12,
                  color: isToday ? accent : null,
                  fontWeight: isToday ? FontWeight.bold : null,
                ),
          )
        else
          // In the date's line, so the lessons stay level with the other
          // days: "28.11 · Schulsamstag · wie Fr".
          Tooltip(
            message: tr("{0}: ausnahmsweise Schule" "{1}", [
              tr(extra.name),
              calendarDay.derivedFrom == null
                  ? ""
                  : tr("\n{0} – noch nicht im Register eingetragen",
                      [calendarDay.derivedFrom])
            ]),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(
                color: extraColor.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                "${DateFormat("dd.MM", dateLocale).format(calendarDay.date)} · "
                "${tr(extra.name)}"
                "${calendarDay.derivedFrom == null ? "" : tr(" · wie {0}", [
                        (ExtraSchoolDay.weekdayNames[extra.timetableOf] ?? "")
                            .substring(0, 2)
                      ])}",
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: DefaultTextStyle.of(context).style.copyWith(
                    fontSize: 12,
                    color: extraColor,
                    fontWeight: FontWeight.bold),
              ),
            ),
          ),
        if (chunks.isNotEmpty) ...[
          for (var i = 0; i < chunks.length; i++) ...[
            Expanded(
              flex: chunks[i].first.fromHour -
                  (i == 0 ? 0 : _lastHour(chunks[i - 1])) -
                  1,
              child: Container(),
            ),
            Expanded(
              flex: _lastHour(chunks[i]) - chunks[i].first.fromHour + 1,
              child: _HoursChunk(
                now: now,
                lessonTimes: lessonTimes,
                absenceMarks: absenceMarks,
                notes: notes,
                planned: planned,
                hours: chunks[i],
                subjectNicks: subjectNicks,
                day: calendarDay,
                selectedHour: selectedHour,
                isSelected: isSelected,
                colorBackground: colorBackground,
                subjectThemes: subjectThemes,
              ),
            )
          ],
          Expanded(
            flex: max - calendarDay.toHour,
            child: Container(),
          )
        ] else
          Expanded(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 32, bottom: 4),
                  child: SizedBox(
                    height: 75,
                    width: 75,
                    child: extra != null
                        ? Icon(Icons.school,
                            color: extraColor, size: holidayIconSize)
                        : findHolidayIconForSeason(
                            calendarDay.date,
                            Theme.of(context).iconTheme.color!,
                            holidayIconSize,
                          ),
                  ),
                ),
                Text(
                  // No lessons entered yet, but there is school.
                  extra != null ? tr("Schule") : tr("Frei"),
                  textAlign: TextAlign.center,
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(color: extra != null ? extraColor : null),
                ),
                if (extra != null)
                  Padding(
                    padding: const EdgeInsets.all(4),
                    child: Text(
                      tr("Stunden noch nicht eingetragen"),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
    // Today is marked only in its heading (#36): the name and date in the
    // accent colour, nothing around the lessons.
    return column;
  }
}

class HourWidget extends StatelessWidget {
  final CalendarHour hour;
  final CalendarDay day;
  final BuiltMap<String, String> subjectNicks;
  final bool isSelected;
  final Color backgroundColor;
  final Color selectedBackgroundColor;

  /// Over already: drawn faded, so "now" is easy to find (#21).
  final bool isOver;

  /// What the register knows about being away in this lesson (#30).
  final AbsenceMark absenceMark;

  /// Planned for oneself as away (#30).
  final bool planned;

  /// A note belongs to this lesson (#29).
  final bool hasNote;

  const HourWidget({
    super.key,
    this.isOver = false,
    this.absenceMark = AbsenceMark.none,
    this.planned = false,
    this.hasNote = false,
    required this.hour,
    required this.subjectNicks,
    required this.day,
    required this.isSelected,
    required this.backgroundColor,
    required this.selectedBackgroundColor,
  });
  @override
  Widget build(BuildContext context) {
    // The register's own state wins over a plan for the same lesson.
    final stripeColor = absenceMark != AbsenceMark.none
        ? absenceMarkColor(absenceMark)
        : planned
            ? plannedAbsenceColor
            : null;
    final stripeLabel = switch (absenceMark) {
      AbsenceMark.none => tr("Abwesenheit geplant"),
      AbsenceMark.announced => tr("Abwesenheit gemeldet"),
      AbsenceMark.justified => tr("Abwesend (entschuldigt)"),
      AbsenceMark.pending => tr("Abwesend – noch nicht entschuldigt"),
      AbsenceMark.notJustified => tr("Abwesend – nicht entschuldigt"),
    };
    return Flexible(
      flex: hour.length,
      child: ClipRect(
        child: InkWell(
          onTap: () {
            actions.calendarActions.select(
              CalendarSelection((b) => b
                ..date = day.date
                ..hour = hour.fromHour),
            );
          },
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: hour.warning
                  ? const Border(
                      left: BorderSide(color: Colors.red, width: 5),
                    )
                  : null,
              color: isSelected ? selectedBackgroundColor : backgroundColor,
            ),
            child: Stack(
              children: [
                // #30: away in this lesson – struck through like the sign at
                // the end of a speed limit; grey when only planned.
                if (stripeColor != null)
                  Positioned.fill(
                    child: Tooltip(
                      message: stripeLabel,
                      child: CustomPaint(
                        painter: AbsenceStripes(stripeColor),
                      ),
                    ),
                  ),
                Positioned.fill(
                    child: Opacity(
                  opacity: isOver ? 0.4 : 1,
                  child: Center(
                    // Shrinks rather than overflows when a single lesson has
                    // subject, teacher and room to show.
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            subjectNicks[hour.subject.toLowerCase()] ??
                                hour.subject,
                            maxLines: 1,
                            softWrap: false,
                          ),
                          if (hour.teachers.isNotEmpty)
                            const SizedBox(
                              height: 5,
                            ),
                          for (final teacher in hour.teachers)
                            Text(
                              teacher.lastName,
                              maxLines: 1,
                              softWrap: false,
                              style: DefaultTextStyle.of(context)
                                  .style
                                  .copyWith(fontSize: 11),
                            ),
                          if (hour.rooms.isNotEmpty)
                            const SizedBox(
                              height: 5,
                            ),
                          for (final room in hour.rooms)
                            Text(
                              room,
                              maxLines: 1,
                              softWrap: false,
                              style: DefaultTextStyle.of(context)
                                  .style
                                  .copyWith(fontSize: 11),
                            ),
                        ],
                      ),
                    ),
                  ),
                )),
                if (hasNote)
                  Positioned(
                    bottom: 2,
                    left: hour.warning ? 7 : 3,
                    child: Icon(
                      Icons.sticky_note_2,
                      size: 12,
                      color: Theme.of(context).colorScheme.secondary,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Parallel strokes from bottom left to top right, like the German sign at
/// the end of all restrictions.
class AbsenceStripes extends CustomPainter {
  const AbsenceStripes(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withValues(alpha: 0.85)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    // Strokes at 45° over the whole lesson, from corner to corner; the cell
    // clips what reaches beyond it.
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    const gap = 9.0;
    for (var x = -size.height; x < size.width + gap; x += gap) {
      canvas.drawLine(
        Offset(x, size.height),
        Offset(x + size.height, 0),
        paint,
      );
    }
    canvas.restore();
    // A faint wash, so the lesson reads as "away" at a glance.
    canvas.drawRect(
        Offset.zero & size, Paint()..color = color.withValues(alpha: 0.10));
  }

  @override
  bool shouldRepaint(AbsenceStripes oldDelegate) => oldDelegate.color != color;
}

bool _dateIsNear(UtcDateTime date1, UtcDateTime date2) {
  return date1.difference(date2).inDays.abs() <= 3;
}

Widget findHolidayIconForSeason(UtcDateTime date, Color color, double size) {
  // Weekends
  if (date.weekday >= 6) {
    return Icon(
      Icons.weekend,
      color: color,
      size: size,
    );
  }
  final month = date.month;
  final day = date.day;
  // Summer
  if (month >= 6 && month <= 9) {
    return Icon(
      Icons.beach_access,
      size: size,
      color: color,
    );
  }
  // Christmas
  if (month == 12 && day >= 22 || month == 1 && day <= 10) {
    return Icon(
      Icons.ac_unit_rounded,
      size: size,
      color: color,
    );
  }
  // Halloween
  if (month == 10 && day >= 24 || month == 11 && day <= 8) {
    return SvgPicture.asset(
      "assets/halloween.svg",
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
      height: size,
      width: size,
    );
  }
  // Easter
  final easter = calculateEaster(date.year);
  if (_dateIsNear(date, easter)) {
    return SvgPicture.asset(
      "assets/easter.svg",
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
      height: size,
      width: size,
    );
  }
  // Carnival
  final carnival = easter.subtract(const Duration(days: 47));
  if (_dateIsNear(date, carnival)) {
    return SvgPicture.asset(
      "assets/carnival.svg",
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
      height: size,
      width: size,
    );
  }

  // Default
  return Icon(
    Icons.celebration,
    size: size,
    color: color,
  );
}

// `calculateEaster` moved to school_year.dart, where the default holiday dates
// need it too; it is re-exported here so the existing callers are unchanged.
