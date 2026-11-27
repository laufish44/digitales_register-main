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

/// One page with everything the app can work out from the register's data.
library;

import 'package:dr/i18n.dart';
import 'package:dr/ui/current_lesson.dart';
import 'package:dr/ui/year_review.dart';
import 'package:dr/app_state.dart';
import 'package:dr/data.dart';
import 'package:dr/lesson_times.dart';
import 'package:dr/school_year.dart';
import 'package:dr/stats.dart';
import 'package:dr/utc_date_time.dart';
import 'package:dr/util.dart';
import 'package:flutter/material.dart';
import 'package:responsive_scaffold/responsive_scaffold.dart';

Map<int, String> get _weekdayNames =>
    {for (final e in _weekdayNamesDe.entries) e.key: tr(e.value)};

const _weekdayNamesDe = {
  DateTime.monday: "Montag",
  DateTime.tuesday: "Dienstag",
  DateTime.wednesday: "Mittwoch",
  DateTime.thursday: "Donnerstag",
  DateTime.friday: "Freitag",
  DateTime.saturday: "Samstag",
  DateTime.sunday: "Sonntag",
};

List<String> get _monthNames => [for (final m in _monthNamesDe) tr(m)];

const _monthNamesDe = [
  "Jänner",
  "Februar",
  "März",
  "April",
  "Mai",
  "Juni",
  "Juli",
  "August",
  "September",
  "Oktober",
  "November",
  "Dezember",
];

class StatisticsPage extends StatelessWidget {
  const StatisticsPage({
    super.key,
    required this.grades,
    required this.absences,
    required this.calendar,
    required this.dashboard,
    required this.limitPercentage,
    required this.holidays,
    required this.lastSchoolDay,
    required this.lessonTimes,
    this.ignoredForAverage = const [],
    required this.loading,
  });

  final GradesState grades;
  final AbsencesState absences;
  final CalendarState calendar;
  final DashboardState dashboard;
  final int limitPercentage;
  final List<HolidayPeriod> holidays;
  final UtcDateTime? lastSchoolDay;
  final List<LessonTime> lessonTimes;
  final List<String> ignoredForAverage;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: ResponsiveAppBar(title: PageTitle(tr("Statistik"))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (loading)
            const Padding(
              padding: EdgeInsets.all(16),
              child: LinearProgressIndicator(),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
            child: Card(
              child: ListTile(
                leading: const Icon(Icons.auto_awesome),
                title: Text(tr("Schuljahr im Rückblick")),
                subtitle: Text(
                    tr("Bestes Fach, Fehlstunden, Tests und Notenverlauf – "
                        "auch als Bild zum Teilen")),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context, rootNavigator: true).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const YearReviewPageContainer(),
                  ),
                ),
              ),
            ),
          ),
          _GradeStatistics(grades: grades, ignored: ignoredForAverage),
          _ReportForecastSection(grades: grades),
          _AbsenceStatistics(
            absences: absences,
            calendar: calendar,
            limitPercentage: limitPercentage,
            lessonTimes: lessonTimes,
            holidays: holidays,
            lastSchoolDay: lastSchoolDay,
          ),
          _EntryStatistics(dashboard: dashboard, calendar: calendar),
          _YearStatistics(
            holidays: holidays,
            lastSchoolDay: lastSchoolDay,
          ),
        ],
      ),
    );
  }
}

/// A heading with a card below it — the page is a stack of these.
class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.children,
    this.emptyText,
  });

  final String title;
  final List<Widget> children;
  final String? emptyText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
          child: Text(title, style: theme.textTheme.headlineSmall),
        ),
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: children.isEmpty && emptyText != null
                  ? [
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(emptyText!),
                      ),
                    ]
                  : children,
            ),
          ),
        ),
      ],
    );
  }
}

/// Label, value, and a bar showing the share — how the distributions are shown.
class _BarRow extends StatelessWidget {
  const _BarRow({
    required this.label,
    required this.count,
    required this.total,
    this.highlight = false,
    this.valueOverride,
  });

  final String label;
  final int count;
  final int total;
  final bool highlight;

  /// Shown instead of "count · share", when the share of the bar and the
  /// number worth reading are not the same thing.
  final String? valueOverride;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final share = AbsenceStats.share(count, total);
    final color =
        highlight ? theme.colorScheme.error : theme.colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(label)),
              Text(
                valueOverride ??
                    "$count · ${gradeAverageFormat.format(share)} %",
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: highlight ? FontWeight.bold : null,
                  color: highlight ? color : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: total <= 0 ? 0 : count / total,
              minHeight: 6,
              backgroundColor: theme.dividerColor,
              valueColor: AlwaysStoppedAnimation(color),
            ),
          ),
        ],
      ),
    );
  }
}

/// The one number of a section worth reading from across the room.
class _BigNumber extends StatelessWidget {
  const _BigNumber({
    required this.value,
    required this.unit,
    required this.label,
    this.highlight = false,
  });

  final String value, unit, label;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = highlight ? theme.colorScheme.error : null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Row(
        children: [
          Text(
            value,
            style: theme.textTheme.displaySmall
                ?.copyWith(fontWeight: FontWeight.bold, color: color),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(unit,
                    style: theme.textTheme.titleMedium?.copyWith(color: color)),
                Text(label, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "Mo, 14.09.2026"
String _formatDayLong(UtcDateTime date) {
  const short = {
    DateTime.monday: "Mo",
    DateTime.tuesday: "Di",
    DateTime.wednesday: "Mi",
    DateTime.thursday: "Do",
    DateTime.friday: "Fr",
    DateTime.saturday: "Sa",
    DateTime.sunday: "So",
  };
  final day = date.day.toString().padLeft(2, "0");
  final month = date.month.toString().padLeft(2, "0");
  return "${short[date.weekday]}, $day.$month.${date.year}";
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value, this.hint});

  final String label, value;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      title: Text(label),
      subtitle: hint == null ? null : Text(hint!),
      trailing:
          Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
    );
  }
}

class _GradeStatistics extends StatelessWidget {
  const _GradeStatistics({required this.grades, this.ignored = const []});

  final GradesState grades;

  /// Subjects left out of the overall average, as on the grades page.
  final List<String> ignored;

  String _grade(double scaledByHundred) =>
      gradeAverageFormat.format(scaledByHundred / 100);

  @override
  Widget build(BuildContext context) {
    final semester = grades.semester;
    final all = <GradeAll>[];
    final perSubject = <String, double>{};
    final countPerSubject = <String, int>{};

    for (final subject in grades.subjects) {
      final subjectGrades = subject.basicGrades(semester) ?? const <GradeAll>[];
      final counting = subjectGrades.where(countsTowardsAverage).toList();
      all.addAll(subjectGrades);
      final average = GradeStats.subjectAverage(subjectGrades);
      if (average != null) {
        perSubject[subject.name] = average;
        countPerSubject[subject.name] = counting.length;
      }
    }

    // The headline number matches the grades page (mean of the subject
    // averages). Pooling every grade gives a different figure, so it is shown
    // as well, but labelled as what it is.
    final overall =
        GradeStats.overallAverage(grades.subjects, semester, ignored: ignored);
    final pooled = GradeStats.weightedAverage(all);
    if (pooled == null) {
      return _Section(
        title: tr("Noten"),
        emptyText: tr("Noch keine Noten geladen."),
        children: [],
      );
    }

    final spread = GradeStats.spread(all)!;
    final trend = GradeStats.trendPerMonth(all);
    final improvement = GradeStats.improvement(all);
    final byType = GradeStats.averageByType(all);
    final sorted = perSubject.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final perMonth = <String, int>{};
    for (final grade in all.where(countsTowardsAverage)) {
      final key = "${grade.date.year}-"
          "${grade.date.month.toString().padLeft(2, "0")}";
      perMonth.update(key, (v) => v + 1, ifAbsent: () => 1);
    }
    final countingTotal = all.where(countsTowardsAverage).length;

    return _Section(
      title: tr("Noten"),
      children: [
        _Row(
          label: tr("Gesamtschnitt"),
          value: overall == null ? "/" : _grade(overall),
          hint: tr("Schnitt der Fächerschnitte, wie in der Notenübersicht"),
        ),
        _Row(
          label: tr("Schnitt aller Noten"),
          value: _grade(pooled),
          hint: tr("Jede Note nach ihrem Gewicht, egal aus welchem Fach"),
        ),
        _Row(label: tr("Anzahl Noten"), value: "$countingTotal"),
        _Row(label: tr("Beste Note"), value: _grade(spread.best)),
        _Row(label: tr("Schlechteste Note"), value: _grade(spread.worst)),
        _Row(
          label: tr("Streuung"),
          value: "± ${_grade(spread.standardDeviation)}",
          hint: tr("Je kleiner, desto gleichmäßiger"),
        ),
        if (trend != null)
          _Row(
            label: tr("Trend pro Monat"),
            value: "${trend >= 0 ? "+" : ""}"
                "${gradeAverageFormat.format(trend)}",
          ),
        if (improvement != null)
          _Row(
            label: tr("2. gegen 1. Hälfte"),
            value: "${improvement >= 0 ? "+" : ""}"
                "${gradeAverageFormat.format(improvement)}",
          ),
        if (sorted.isNotEmpty) ...[
          const Divider(),
          _SubHeading(tr("Nach Fach")),
          for (final entry in sorted)
            _Row(
              label: entry.key,
              value: _grade(entry.value),
              hint: tr("{0} Noten", [countPerSubject[entry.key]]),
            ),
          _Row(label: tr("Bestes Fach"), value: sorted.first.key),
          _Row(label: tr("Schwächstes Fach"), value: sorted.last.key),
        ],
        if (byType.length > 1) ...[
          const Divider(),
          _SubHeading(tr("Nach Art der Bewertung")),
          for (final entry in byType.entries)
            _Row(label: entry.key, value: _grade(entry.value)),
        ],
        if (perMonth.length > 1) ...[
          const Divider(),
          _SubHeading(tr("Noten pro Monat")),
          for (final entry
              in (perMonth.entries.toList()
                ..sort((a, b) => a.key.compareTo(b.key))))
            _BarRow(
              label: _monthLabel(entry.key),
              count: entry.value,
              total: countingTotal,
            ),
        ],
      ],
    );
  }
}

/// What each subject's average rounds to on the report card (8).
class _ReportForecastSection extends StatelessWidget {
  const _ReportForecastSection({required this.grades});

  final GradesState grades;

  @override
  Widget build(BuildContext context) {
    final forecasts =
        ReportForecast.forSubjects(grades.subjects, grades.semester);
    if (forecasts.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final close = forecasts.where((f) => f.close).length;
    return _Section(
      title: tr("Zeugnis-Prognose"),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Text(
            tr(
                "Der jetzige Schnitt jedes Fachs, auf eine ganze Note gerundet. "
                "„Knapp“ heißt: höchstens 0,1 von der Grenze entfernt – "
                "{0}. "
                "Die Lehrer entscheiden am Ende selbst.",
                [
                  close == 0
                      ? tr("gerade kein Fach")
                      : close == 1
                          ? tr("1 Fach")
                          : tr("{0} Fächer", [close])
                ]),
            style: theme.textTheme.bodySmall,
          ),
        ),
        for (final f in forecasts)
          ListTile(
            dense: true,
            title: Text(f.subject),
            subtitle: Text(tr(
                "Schnitt {0}", [gradeAverageFormat.format(f.average / 100)])),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (f.close)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Chip(
                      label: Text(tr("knapp")),
                      visualDensity: VisualDensity.compact,
                      labelStyle: theme.textTheme.labelSmall,
                      side: BorderSide(color: theme.colorScheme.tertiary),
                    ),
                  ),
                Text(
                  "${f.grade}",
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: f.failing ? theme.colorScheme.error : null,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _AbsenceStatistics extends StatelessWidget {
  const _AbsenceStatistics({
    required this.absences,
    required this.calendar,
    required this.limitPercentage,
    required this.lessonTimes,
    this.holidays = const [],
    this.lastSchoolDay,
  });

  final AbsencesState absences;
  final CalendarState calendar;
  final int limitPercentage;
  final List<LessonTime> lessonTimes;
  final List<HolidayPeriod> holidays;
  final UtcDateTime? lastSchoolDay;

  @override
  Widget build(BuildContext context) {
    final statistic = absences.statistic;
    final groups = absences.absences.toList();
    if (statistic == null) {
      return _Section(
        title: tr("Absenzen"),
        emptyText: tr("Noch keine Absenzen geladen."),
        children: [],
      );
    }

    final missed = AbsenceStats.missedLessons(groups);
    final percentage = AbsenceStats.missedPercentage(statistic);
    // Counted on the days of the school calendar with the lessons from the
    // register's calendar, rather than worked back out of the register's
    // percentage — which is what makes "until the end of the year" possible.
    final days = schoolDaysOfYear(
      now,
      holidays: holidays,
      lastSchoolDay: lastSchoolDay,
    );
    final year = AbsenceStats.yearBudget(
      absences: groups,
      calendar: calendar,
      now: now,
      limitPercentage: limitPercentage.toDouble(),
      schoolDays: days,
    );
    final budget = AbsenceStats.budget(
      statistic: statistic,
      absences: groups,
      limitPercentage: limitPercentage.toDouble(),
    );
    final lateDays = AbsenceStats.lateArrivalsByDay(groups);
    final earlyLeaves = AbsenceStats.earlyLeaves(groups);
    final subjectLoad = AbsenceStats.subjectLoad(
      absences: groups,
      calendar: calendar,
      now: now,
      schoolDays: days,
    );

    final byWeekday = AbsenceStats.missedByWeekday(groups);
    final byLesson = AbsenceStats.missedByLesson(groups);
    final byMonth = AbsenceStats.missedByMonth(groups);
    final bySubject =
        AbsenceStats.missedBySubject(absences: groups, calendar: calendar);

    final lessonTotal = byLesson.values.fold<int>(0, (a, b) => a + b);
    final weekdayTotal = byWeekday.values.fold<int>(0, (a, b) => a + b);
    final monthTotal = byMonth.values.fold<int>(0, (a, b) => a + b);
    final subjectTotal =
        bySubject.bySubject.values.fold<int>(0, (a, b) => a + b);

    final worstLesson = _largestKey(byLesson);
    final worstWeekday = _largestKey(byWeekday);

    return _Section(
      title: tr("Absenzen"),
      children: [
        _Row(label: tr("Versäumte Stunden"), value: "${missed.round()}"),
        // Two percentages, because one number cannot mean both things: missing
        // the first day of the year is 100 % of what has happened so far and
        // almost nothing of the year.
        if (year != null) ...[
          // The register's own figure when it has one: it is what the limit
          // is checked against, and it counts lessons only up to a cut-off of
          // its own, so a count up to today would read lower.
          _Row(
            label: tr("Anteil bisher"),
            value:
                "${gradeAverageFormat.format(percentage ?? year.percentageSoFar)} %",
            hint: percentage != null
                ? tr("laut Register")
                : tr("von den {0} Stunden, die bisher " "stattgefunden haben",
                    [year.census.elapsed]),
          ),
          _Row(
            label: tr("Anteil am Schuljahr"),
            value: "${gradeAverageFormat.format(year.percentageOfYear)} %",
            hint: tr(
                "von allen {0} Stunden des Schuljahres", [year.census.total]),
          ),
        ] else if (percentage != null)
          _Row(
            label: tr("Anteil"),
            value: "${gradeAverageFormat.format(percentage)} %",
            hint: tr("laut Register"),
          ),
        if (statistic.counter != null)
          _Row(label: tr("Absenzen"), value: "${statistic.counter}"),
        if (statistic.justified != null)
          _Row(label: tr("Entschuldigt"), value: "${statistic.justified}"),
        if (statistic.notJustified != null)
          _Row(
              label: tr("Nicht entschuldigt"),
              value: "${statistic.notJustified}"),
        if (statistic.delayed != null)
          _Row(label: tr("Verspätungen"), value: "${statistic.delayed}"),
        if (statistic.counterForSchool != null)
          _Row(
            label: tr("Im Auftrag der Schule"),
            value: "${statistic.counterForSchool}",
          ),
        if (year != null) ...[
          const Divider(),
          _SubHeading(
            tr("Wie viel noch geht"),
            hint: tr(
                "Bis zum Ende des Schuljahres, gerechnet auf alle "
                "{0} Stunden",
                [year.census.total]),
          ),
          _BigNumber(
            value: year.exceeded
                ? "${(-year.remainingLessons).ceil()}"
                : "${year.remainingLessons.floor()}",
            unit: tr("Stunden"),
            label: year.exceeded
                ? tr("über der Grenze von {0} %", [limitPercentage])
                : tr("kannst du noch fehlen"),
            highlight: year.exceeded,
          ),
          if (!year.exceeded) ...[
            _Row(
              label: tr("Das sind"),
              value: tr("{0} ganze Schultage", [year.remainingDays.floor()]),
              hint: tr("bei rund " "{0} " "Stunden am Tag",
                  [gradeAverageFormat.format(year.census.lessonsPerDay)]),
            ),
            _Row(
              label: tr("Oder"),
              value: tr("{0} ganze Schulwochen", [year.remainingWeeks.floor()]),
            ),
          ],
          _Row(
            label: tr("Erlaubt im ganzen Jahr"),
            value: tr("{0} Stunden", [year.allowedLessons.floor()]),
            hint: tr(
                "Grenze: {0} % von {1}", [limitPercentage, year.census.total]),
          ),
          _Row(
            label: tr("Stunden bisher / im Jahr"),
            value: "${year.census.elapsed} / ${year.census.total}",
            hint: year.census.schoolDays == null
                ? tr("aus dem Stundenplan gezählt, nicht geschätzt")
                : tr(
                    "{0} Schultage laut Schulkalender, "
                    "Stunden aus dem Stundenplan",
                    [year.census.schoolDays]),
          ),
        ] else if (budget != null) ...[
          const Divider(),
          _SubHeading(
            tr("Wie viel noch geht"),
            hint: tr("Der Kalender ist noch nicht geladen — geschätzt aus dem "
                "Prozentsatz des Registers"),
          ),
          _Row(
            label: budget.exceeded ? tr("Über der Grenze") : tr("Noch möglich"),
            value: budget.exceeded
                ? tr("{0} Stunden", [(-budget.remainingLessons).ceil()])
                : tr("{0} Stunden", [budget.remainingLessons.floor()]),
            hint: tr("Grenze: {0} %", [limitPercentage]),
          ),
        ],
        if (lateDays.isNotEmpty) ...[
          const Divider(),
          _SubHeading(
            tr("Verspätungen"),
            hint: tr("{0} Tage, zusammen " "{1} Minuten", [
              lateDays.length,
              lateDays.fold<int>(0, (s, d) => s + d.minutes)
            ]),
          ),
          for (final day in lateDays.take(12))
            _Row(
              label: _formatDayLong(day.date),
              value: "${day.minutes} min",
              hint: day.lessons == 1
                  ? null
                  : tr("{0} Stunden betroffen", [day.lessons]),
            ),
          if (lateDays.length > 12)
            _Row(
              label: "…",
              value: tr("{0} weitere Tage", [lateDays.length - 12]),
            ),
        ],
        if (earlyLeaves.isNotEmpty) ...[
          const Divider(),
          _SubHeading(
            tr("Früher gegangen"),
            hint: tr("{0} Mal, zusammen " "{1} Minuten", [
              earlyLeaves.length,
              earlyLeaves.fold<int>(0, (s, e) => s + e.minutes)
            ]),
          ),
          for (final leave in earlyLeaves.take(8))
            _Row(
              label: _formatDayLong(leave.date),
              value: "${leave.minutes} min",
              hint: LessonTimes.label(lessonTimes, leave.hour),
            ),
        ],
        if (byLesson.isNotEmpty) ...[
          const Divider(),
          _SubHeading(
            tr("Nach Stunde"),
            hint: worstLesson == null
                ? null
                : tr("Am häufigsten fehlst du in der " "{0}",
                    [LessonTimes.label(lessonTimes, worstLesson)]),
          ),
          for (final entry
              in (byLesson.entries.toList()
                ..sort((a, b) => a.key.compareTo(b.key))))
            _BarRow(
              label: LessonTimes.label(lessonTimes, entry.key),
              count: entry.value,
              total: lessonTotal,
              highlight: entry.key == worstLesson,
            ),
        ],
        if (byWeekday.isNotEmpty) ...[
          const Divider(),
          _SubHeading(
            tr("Nach Wochentag"),
            hint: worstWeekday == null
                ? null
                : tr("Am häufigsten am {0}", [_weekdayNames[worstWeekday]]),
          ),
          for (final entry
              in (byWeekday.entries.toList()
                ..sort((a, b) => a.key.compareTo(b.key))))
            _BarRow(
              label: _weekdayNames[entry.key] ?? "?",
              count: entry.value,
              total: weekdayTotal,
              highlight: entry.key == worstWeekday,
            ),
        ],
        if (subjectLoad.isNotEmpty) ...[
          const Divider(),
          _SubHeading(
            tr("Nach Fach, gewichtet"),
            hint: tr(
                "Gemessen in Wochen des jeweiligen Faches: eine versäumte "
                "Italienischstunde bei einer Wochenstunde wiegt so schwer wie "
                "zehn versäumte BWL-Stunden bei zehn Wochenstunden."
                "{0}",
                [
                  bySubject.unmatched > 0
                      ? tr(" {0} Stunden " "lassen sich keinem Fach zuordnen.",
                          [bySubject.unmatched])
                      : ""
                ]),
          ),
          for (final load in subjectLoad)
            _BarRow(
              label: load.subject,
              // The bar is the share of that subject's own lessons, which is
              // the comparable figure; the count stays the raw hours.
              count: load.missedLessons,
              total: load.totalLessons,
              valueOverride: tr("{0} h · " "{1} Wochen", [
                load.missedLessons,
                gradeAverageFormat.format(load.weeksMissed)
              ]),
              highlight: load == subjectLoad.first && subjectLoad.length > 1,
            ),
          const Divider(height: 8),
          _SubHeading(tr("Nach Fach, roh")),
          for (final entry
              in (bySubject.bySubject.entries.toList()
                ..sort((a, b) => b.value.compareTo(a.value))))
            _BarRow(
              label: entry.key,
              count: entry.value,
              total: subjectTotal,
            ),
        ] else ...[
          const Divider(),
          _SubHeading(
            tr("Nach Fach"),
            hint:
                tr("Noch keine Absenzen, die sich einem Fach zuordnen lassen"),
          ),
        ],
        if (byMonth.length > 1) ...[
          const Divider(),
          _SubHeading(tr("Nach Monat")),
          for (final entry
              in (byMonth.entries.toList()
                ..sort((a, b) => a.key.compareTo(b.key))))
            _BarRow(
              label: _monthLabel(entry.key),
              count: entry.value,
              total: monthTotal,
            ),
        ],
      ],
    );
  }
}

class _EntryStatistics extends StatelessWidget {
  const _EntryStatistics({required this.dashboard, required this.calendar});

  final DashboardState dashboard;
  final CalendarState calendar;

  @override
  Widget build(BuildContext context) {
    final entries = Agenda.collect(calendar: calendar, dashboard: dashboard);
    if (entries.isEmpty) {
      return _Section(
        title: tr("Einträge"),
        emptyText: tr("Noch nichts geladen."),
        children: [],
      );
    }

    final seen = <String>{};
    final unique = entries.where((e) => seen.add(e.identity)).toList();
    final exams = unique.where((e) => e.isExam).length;
    final homework = unique.length - exams;

    final perSubject = <String, int>{};
    for (final entry in unique) {
      if (entry.subject.isEmpty) continue;
      perSubject.update(entry.subject, (v) => v + 1, ifAbsent: () => 1);
    }

    return _Section(
      title: tr("Einträge"),
      children: [
        _Row(label: tr("Prüfungen und Tests"), value: "$exams"),
        _Row(label: tr("Hausaufgaben"), value: "$homework"),
        if (perSubject.isNotEmpty) ...[
          const Divider(),
          _SubHeading(tr("Nach Fach")),
          for (final entry
              in (perSubject.entries.toList()
                ..sort((a, b) => b.value.compareTo(a.value))))
            _BarRow(
              label: entry.key,
              count: entry.value,
              total: unique.length,
            ),
        ],
      ],
    );
  }
}

class _YearStatistics extends StatelessWidget {
  const _YearStatistics({required this.holidays, required this.lastSchoolDay});

  final List<HolidayPeriod> holidays;
  final UtcDateTime? lastSchoolDay;

  @override
  Widget build(BuildContext context) {
    final nextHolidays = SchoolYear.nextHolidays(holidays, now: now);
    final lastDay = SchoolYear.lastDay(lastSchoolDay, now: now);
    final schoolDaysLeft = lastSchoolDay == null
        ? null
        : SchoolYear.schoolDaysBetween(now, lastSchoolDay!, holidays: holidays);

    return _Section(
      title: tr("Schuljahr"),
      emptyText: tr("In den Einstellungen unter „Schuljahr“ eintragen."),
      children: [
        if (nextHolidays != null)
          _Row(
            label: nextHolidays.label,
            value: nextHolidays.daysLabel,
            hint: nextHolidays.ongoing
                ? tr("Läuft gerade")
                : tr("Nächste Ferien"),
          ),
        if (lastDay != null)
          _Row(label: tr("Schulende"), value: lastDay.daysLabel),
        if (schoolDaysLeft != null && schoolDaysLeft > 0) ...[
          _Row(label: tr("Schultage übrig"), value: "$schoolDaysLeft"),
          _Row(
            label: tr("Schulwochen übrig"),
            value: gradeAverageFormat.format(schoolDaysLeft / 5),
          ),
        ],
      ],
    );
  }
}

class _SubHeading extends StatelessWidget {
  const _SubHeading(this.text, {this.hint});

  final String text;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text, style: theme.textTheme.titleSmall),
          if (hint != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(hint!, style: theme.textTheme.bodySmall),
            ),
        ],
      ),
    );
  }
}

/// Turns `2026-09` into `September 2026`.
String _monthLabel(String key) {
  final parts = key.split("-");
  if (parts.length != 2) return key;
  final month = int.tryParse(parts[1]);
  if (month == null || month < 1 || month > 12) return key;
  return "${_monthNames[month - 1]} ${parts[0]}";
}

K? _largestKey<K>(Map<K, int> values) {
  K? best;
  var bestCount = -1;
  for (final entry in values.entries) {
    if (entry.value > bestCount) {
      bestCount = entry.value;
      best = entry.key;
    }
  }
  return best;
}
