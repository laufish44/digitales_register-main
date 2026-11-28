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
import 'package:dr/ui/current_lesson.dart';
import 'package:dr/actions/absences_actions.dart';
import 'package:dr/app_state.dart';
import 'package:dr/container/absence_group_container.dart';
import 'package:dr/data.dart';
import 'package:dr/school_year.dart';
import 'package:dr/stats.dart';
import 'package:dr/ui/absence.dart';
import 'package:dr/ui/absence_entry.dart';
import 'package:dr/ui/insights.dart';
import 'package:dr/ui/last_fetched_overlay.dart';
import 'package:dr/ui/no_internet.dart';
import 'package:dr/planned_absences.dart';
import 'package:dr/ui/planned_absences_page.dart'
    show PlannedAbsenceTile, plannedAbsenceColor, showPlanAbsenceDialog;
import 'package:dr/utc_date_time.dart';
import 'package:dr/util.dart';
import 'package:flutter/material.dart';
import 'package:responsive_scaffold/responsive_scaffold.dart';

class AbsencesPage extends StatelessWidget {
  final AbsencesState state;
  final bool noInternet;
  final bool entryEnabled;

  /// Offers "Abwesenheit planen" next to the announcement (#30).
  final bool planEnabled;
  final bool warningEnabled;
  final int warningThreshold;
  final int maxHour;
  final bool budgetEnabled;
  final int weeklyLessons;
  final List<HolidayPeriod> holidays;
  final UtcDateTime? lastSchoolDay;
  final CalendarState calendar;
  final List<LessonTime> lessonTimes;
  final String? signatureName;
  final void Function(AddFutureAbsencePayload) onAddFutureAbsence;
  final void Function(FutureAbsence) onRemoveFutureAbsence;
  final void Function(JustifyAbsencePayload) onJustifyAbsence;

  const AbsencesPage({
    super.key,
    required this.state,
    required this.noInternet,
    required this.entryEnabled,
    this.planEnabled = false,
    required this.warningEnabled,
    required this.warningThreshold,
    required this.maxHour,
    required this.budgetEnabled,
    required this.weeklyLessons,
    required this.holidays,
    required this.lastSchoolDay,
    required this.calendar,
    required this.lessonTimes,
    this.signatureName,
    required this.onAddFutureAbsence,
    required this.onRemoveFutureAbsence,
    required this.onJustifyAbsence,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // The statistics used to hang off this app bar; they have their own
      // entry in the sidebar now.
      appBar: ResponsiveAppBar(title: PageTitle(tr("Absenzen"))),
      body: LastFetchedOverlay(
        lastFetched: state.lastFetched,
        noInternet: noInternet,
        child: AbsencesBody(
          state: state,
          noInternet: noInternet,
          entryEnabled: entryEnabled,
          warningEnabled: warningEnabled,
          warningThreshold: warningThreshold,
          budgetEnabled: budgetEnabled,
          weeklyLessons: weeklyLessons,
          holidays: holidays,
          lastSchoolDay: lastSchoolDay,
          calendar: calendar,
          signatureName: signatureName,
          planEnabled: planEnabled,
          onRemoveFutureAbsence: onRemoveFutureAbsence,
          onJustifyAbsence: onJustifyAbsence,
        ),
      ),
      floatingActionButton: entryEnabled || planEnabled
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                // #30: planning lives here as well as in the calendar.
                if (planEnabled)
                  FloatingActionButton.extended(
                    heroTag: "plan_absence",
                    backgroundColor: plannedAbsenceColor,
                    foregroundColor: Colors.white,
                    onPressed: () => showPlanAbsenceDialog(
                      context,
                      date: UtcDateTime.now().stripTime(),
                      lessonTimes: lessonTimes,
                      defaultSignature: signatureName ?? "",
                    ),
                    icon: const Icon(Icons.event_note),
                    label: Text(tr("Abwesenheit planen")),
                  ),
                if (planEnabled && entryEnabled) const SizedBox(height: 12),
                if (entryEnabled)
                  FloatingActionButton.extended(
                    heroTag: "announce_absence",
                    onPressed: state.submitting
                        ? null
                        : () => addFutureAbsence(
                              context,
                              maxHour: maxHour,
                              lessonTimes: lessonTimes,
                              signatureName: signatureName,
                              onAdd: onAddFutureAbsence,
                            ),
                    icon: const Icon(Icons.event_busy),
                    // "Krank melden" and "vorentschuldigen" are the same thing
                    // on the website: both ask for a range of lessons in the
                    // future (today counts) and both end up at
                    // `absence_future`. Saying both here saves people looking
                    // for a second button that does not exist.
                    label: Text(tr("Krank melden / vorentschuldigen")),
                  ),
              ],
            )
          : null,
    );
  }
}

/// Asks for an absence and hands it to [onAdd].
Future<void> addFutureAbsence(
  BuildContext context, {
  required int maxHour,
  required void Function(AddFutureAbsencePayload) onAdd,
  DateTime? initialDate,
  List<LessonTime> lessonTimes = const [],
  String? signatureName,
}) async {
  final payload = await showAddFutureAbsenceDialog(
    context,
    maxHour: maxHour,
    initialDate: initialDate,
    lessonTimes: lessonTimes,
    initialSignature: signatureName,
  );
  if (payload != null) onAdd(payload);
}

class AbsencesBody extends StatelessWidget {
  final AbsencesState state;
  final bool noInternet;
  final bool entryEnabled;
  final bool warningEnabled;
  final int warningThreshold;
  final bool budgetEnabled;
  final int weeklyLessons;
  final List<HolidayPeriod> holidays;
  final UtcDateTime? lastSchoolDay;
  final CalendarState calendar;
  final String? signatureName;

  /// Lists the planned absences and counts them in the percentages (#30).
  final bool planEnabled;
  final void Function(FutureAbsence) onRemoveFutureAbsence;
  final void Function(JustifyAbsencePayload) onJustifyAbsence;

  const AbsencesBody({
    super.key,
    required this.state,
    required this.noInternet,
    required this.entryEnabled,
    required this.warningEnabled,
    required this.warningThreshold,
    this.budgetEnabled = false,
    this.weeklyLessons = 0,
    this.holidays = const [],
    this.lastSchoolDay,
    required this.calendar,
    this.signatureName,
    this.planEnabled = false,
    required this.onRemoveFutureAbsence,
    required this.onJustifyAbsence,
  });

  @override
  Widget build(BuildContext context) {
    if (!planEnabled) return _build(context, const []);
    return ValueListenableBuilder<List<PlannedAbsence>>(
      valueListenable: PlannedAbsenceStore.current,
      builder: (context, planned, _) => _build(
        context,
        // Still to come and not in the register yet: what the plan adds.
        [
          for (final p in planned)
            if (p.status != PlannedAbsenceStatus.entered && !p.isOver) p
        ],
      ),
    );
  }

  /// Lessons of [planned], counted in the calendar where the day is loaded.
  int _plannedLessons(List<PlannedAbsence> planned) {
    var sum = 0;
    for (final p in planned) {
      final day = calendar.days[p.date];
      if (day != null && day.hours.isNotEmpty) {
        for (final hour in day.hours) {
          for (var h = hour.fromHour; h <= hour.toHour; h++) {
            if (h >= p.fromHour && h <= p.toHour) sum++;
          }
        }
      } else {
        sum += p.toHour - p.fromHour + 1;
      }
    }
    return sum;
  }

  Widget _build(BuildContext context, List<PlannedAbsence> planned) {
    if (state.statistic == null) {
      return noInternet
          ? const NoInternet()
          : const Center(child: CircularProgressIndicator());
    }

    final warning = warningEnabled
        ? AbsenceWarningBanner(
            statistic: state.statistic,
            threshold: warningThreshold,
            notYetJustified: AbsenceStats.notYetJustifiedCount(state.absences),
          )
        : const SizedBox.shrink();

    // One card for both: what is left of the allowance (when switched on) and
    // the register's own counts, instead of two sections to open.
    final overview = AbsenceBudgetCard(
      statistic: state.statistic,
      absences: state.absences.toList(),
      limitPercentage: warningThreshold,
      weeklyLessons: weeklyLessons,
      holidays: holidays,
      lastSchoolDay: lastSchoolDay,
      calendar: calendar,
      showBudget: budgetEnabled,
      plannedLessons: _plannedLessons(planned),
    );

    if (state.absences.isEmpty &&
        state.futureAbsences.isEmpty &&
        planned.isEmpty) {
      return ListView(
        children: [
          warning,
          Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              tr("Noch keine Absenzen"),
              style: Theme.of(context).textTheme.headlineMedium,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      );
    }

    return ListView(children: <Widget>[
      warning,
      overview,
      if (planned.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.all(8.0).copyWith(top: 16),
          child: Text(
            tr("Geplante Abwesenheiten"),
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        for (final p in planned) PlannedAbsenceTile(absence: p),
      ],
      if (state.futureAbsences.isNotEmpty)
        Padding(
          padding: const EdgeInsets.all(8.0).copyWith(top: 16),
          child: Text(
            tr("Im Voraus eingetragene Absenzen"),
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
      for (final futureAbsence in state.futureAbsences)
        FutureAbsenceWidget(
          absence: futureAbsence,
          onRemove: entryEnabled && !state.submitting
              ? () => _confirmRemove(context, futureAbsence)
              : null,
        ),
      if (state.absences.isNotEmpty)
        Padding(
          padding: const EdgeInsets.all(8.0).copyWith(top: 16),
          child: Text(
            tr("Absenzen"),
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
      ...List.generate(
        state.absences.length,
        (n) {
          final index = state.absences.length - n - 1;
          return AbsenceGroupContainer(
            group: index,
            // Only an absence still waiting for it can be justified; one that
            // is already "entschuldigt" or "nicht entschuldigt" stays as the
            // school decided (#23).
            onJustify: entryEnabled &&
                    !state.submitting &&
                    state.absences[index].justified ==
                        AbsenceJustified.notYetJustified
                ? () => _justify(context, state.absences[index])
                : null,
          );
        },
      ),
      const SizedBox(height: 80),
    ]);
  }

  Future<void> _confirmRemove(
      BuildContext context, FutureAbsence absence) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr("Vorentschuldigung entfernen?")),
        content: Text(
          tr("Die im Voraus eingetragene Absenz wird gelöscht."),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr("Abbrechen")),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr("Entfernen")),
          ),
        ],
      ),
    );
    if (confirmed == true) onRemoveFutureAbsence(absence);
  }

  Future<void> _justify(BuildContext context, AbsenceGroup group) async {
    final payload = await showJustifyAbsenceDialog(
      context,
      group: group,
      initialSignature: signatureName,
      selfDeclarations: state.selfDeclarationActive
          ? state.selfDeclarations.toList()
          : const [],
      selfDeclarationMandatory: state.selfDeclarationMandatory,
    );
    if (payload != null) onJustifyAbsence(payload);
  }
}

/// "Du kannst noch X Stunden fehlen", and what that means in practice.
class AbsenceBudgetCard extends StatelessWidget {
  const AbsenceBudgetCard({
    super.key,
    required this.statistic,
    required this.absences,
    required this.limitPercentage,
    required this.weeklyLessons,
    required this.holidays,
    required this.lastSchoolDay,
    required this.calendar,
    this.showBudget = true,
    this.plannedLessons = 0,
  });

  /// Lessons of the planned absences still to come (#30).
  final int plannedLessons;

  /// "12,3 %", with the planned ones in brackets: "12,3 % (14,0 % mit geplanten)".
  String _withPlanned(double percentage, double missed) {
    final base = "${gradeAverageFormat.format(percentage)} %";
    if (plannedLessons <= 0 || missed <= 0) return base;
    final planned = percentage * (missed + plannedLessons) / missed;
    return tr("{0} ({1} % mit geplanten)",
        [base, gradeAverageFormat.format(planned)]);
  }

  final AbsenceStatistic? statistic;

  /// Whether to work out what is left of the allowance. Without it the card
  /// shows only the register's counts.
  final bool showBudget;
  final List<AbsenceGroup> absences;
  final int limitPercentage;

  /// 0 means "work it out from the calendar".
  final int weeklyLessons;

  final List<HolidayPeriod> holidays;
  final UtcDateTime? lastSchoolDay;
  final CalendarState calendar;

  /// Lessons per week, from the setting or from what a normal week in the
  /// calendar holds. Null when neither is available.
  int? get _lessonsPerWeek => weeklyLessons > 0
      ? weeklyLessons
      : AbsenceStats.weeklyLessonsFromCalendar(calendar);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final missed = AbsenceStats.missedLessons(absences);
    // The whole school year, counted on the days of the school calendar - the
    // same figure as on the statistics page. Worked back out of the register's
    // percentage only while the calendar is not there yet; that estimate only
    // knows the lessons so far, not the year.
    final year = !showBudget
        ? null
        : AbsenceStats.yearBudget(
            absences: absences,
            calendar: calendar,
            now: now,
            limitPercentage: limitPercentage.toDouble(),
            schoolDays: schoolDaysOfYear(
              now,
              holidays: holidays,
              lastSchoolDay: lastSchoolDay,
            ),
          );
    final budget = !showBudget || year != null
        ? null
        : AbsenceStats.budget(
            statistic: statistic,
            absences: absences,
            limitPercentage: limitPercentage.toDouble(),
          );
    final registerPercentage = AbsenceStats.missedPercentage(statistic);
    if (year == null && budget == null) {
      if (statistic == null) return const SizedBox.shrink();
      return Card(
        margin: const EdgeInsets.fromLTRB(8, 8, 8, 0),
        child: ExpansionTile(
          leading: const Icon(Icons.bar_chart),
          title: Text(tr("Statistik")),
          subtitle: registerPercentage == null
              ? null
              : Text(tr("{0} der Stunden gefehlt",
                  [_withPlanned(registerPercentage, missed)])),
          children: [
            ..._registerRows(context, statistic!),
            const SizedBox(height: 8),
          ],
        ),
      );
    }

    final remaining = year?.remainingLessons ?? budget!.remainingLessons;
    final allowed = year?.allowedLessons ?? budget!.allowedLessons;
    final exceeded = remaining < 0;
    final perWeek = _lessonsPerWeek;
    final weeksLeft = _weeksLeft();

    return Card(
      margin: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      child: ExpansionTile(
        leading: Icon(
          exceeded ? Icons.error_outline : Icons.timelapse,
          color: exceeded ? theme.colorScheme.error : null,
        ),
        title: Text(
          exceeded
              ? tr("Du bist {0} Stunden über der Grenze", [(-remaining).ceil()])
              : tr("Du kannst noch {0} Stunden fehlen", [remaining.floor()]),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text(
          year != null
              ? tr("bis zum Schulende – Grenze {0} % des Schuljahres",
                  [limitPercentage])
              : tr("bis zur Grenze von {0} %", [limitPercentage]),
        ),
        children: [
          _row(context, tr("Bisher versäumt"),
              tr("{0} Stunden", [missed.round()]),
              hint: plannedLessons > 0
                  ? tr("dazu {0} Stunden geplant", [plannedLessons])
                  : null),
          if (year != null) ...[
            // The register's figure when there is one: the limit is checked
            // against it, and it only counts lessons up to a cut-off of its
            // own, so counting up to today reads lower than the register.
            _row(
              context,
              tr("Anteil bisher"),
              _withPlanned(registerPercentage ?? year.percentageSoFar, missed),
              hint: registerPercentage != null
                  ? tr("laut Register")
                  : tr("von {0} Stunden bis heute", [year.census.elapsed]),
            ),
            _row(
              context,
              tr("Anteil am Schuljahr"),
              _withPlanned(year.percentageOfYear, missed),
            ),
            _row(
              context,
              tr("Stunden im Schuljahr"),
              "${year.census.total}",
              hint: year.census.schoolDays == null
                  ? tr("Aus dem Stundenplan gezählt")
                  : tr("{0} Schultage laut Schulkalender",
                      [year.census.schoolDays]),
            ),
          ] else ...[
            _row(
              context,
              tr("Anteil bisher"),
              _withPlanned(budget!.percentage, missed),
              hint: tr("laut Register"),
            ),
            _row(
              context,
              tr("Stunden im Schuljahr"),
              tr("rund {0}", [budget.estimatedTotalLessons.round()]),
              hint: tr("Aus der Prozentangabe des Registers zurückgerechnet – "
                  "genauer, sobald der Kalender geladen ist"),
            ),
          ],
          _row(
            context,
            tr("Erlaubt bis zur Grenze"),
            tr("{0} Stunden", [allowed.floor()]),
          ),
          if (!exceeded && weeksLeft != null && weeksLeft > 0)
            _row(
              context,
              tr("Auf die restlichen Wochen verteilt"),
              tr("{0} " "Stunden pro Woche",
                  [gradeAverageFormat.format(remaining / weeksLeft)]),
              hint: tr("{0} Schulwochen bis " "zum {1}", [
                gradeAverageFormat.format(weeksLeft),
                _formatDay(lastSchoolDay!)
              ]),
            ),
          if (!exceeded && perWeek != null)
            _row(
              context,
              tr("Das sind"),
              tr("{0} ganze " "Schulwochen",
                  [gradeAverageFormat.format(remaining / perWeek)]),
              hint: weeklyLessons > 0
                  ? tr("{0} Stunden pro Woche (eingestellt)", [perWeek])
                  : tr(
                      "{0} Stunden pro Woche (aus dem Stundenplan)", [perWeek]),
            ),
          if (!exceeded && perWeek != null)
            _row(
              context,
              tr("Oder"),
              tr("{0} ganze Schultage", [(remaining / (perWeek / 5)).floor()]),
              hint: tr("bei rund {0} " "Stunden am Tag",
                  [gradeAverageFormat.format(perWeek / 5)]),
            ),
          if (statistic != null) ...[
            const Divider(),
            ..._registerRows(context, statistic!),
          ],
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  /// School weeks between today and the last day of school.
  double? _weeksLeft() {
    if (lastSchoolDay == null) return null;
    final days = SchoolYear.schoolDaysBetween(
      now,
      lastSchoolDay!,
      holidays: holidays,
    );
    if (days <= 0) return null;
    return days / 5;
  }

  Widget _row(BuildContext context, String label, String value,
      {String? hint}) {
    return ListTile(
      dense: true,
      title: Text(label),
      subtitle: hint == null ? null : Text(hint),
      trailing:
          Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
    );
  }

  /// What the register counts itself. Its percentage is shown above as
  /// "Anteil bisher".
  List<Widget> _registerRows(BuildContext context, AbsenceStatistic stat) => [
        if (stat.counter != null)
          _row(context, tr("Absenzen"), "${stat.counter}"),
        if (stat.justified != null)
          _row(context, tr("Entschuldigte Absenzen"), "${stat.justified}"),
        if (stat.notJustified != null)
          _row(context, tr("Nicht entschuldigte Absenzen"),
              "${stat.notJustified}"),
        if (stat.counterForSchool != null)
          _row(context, tr("Absenzen im Auftrag der Schule"),
              "${stat.counterForSchool}"),
        if (stat.delayed != null)
          _row(context, tr("Verspätungen"), "${stat.delayed}"),
      ];

  static String _formatDay(UtcDateTime date) =>
      "${date.day}.${date.month}.${date.year}";
}
