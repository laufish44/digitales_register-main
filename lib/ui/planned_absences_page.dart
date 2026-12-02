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

import 'package:dr/i18n.dart';
import 'dart:io';

import 'package:dr/app_state.dart';
import 'package:dr/lesson_times.dart';
import 'package:dr/main.dart' show navigatorKey;
import 'package:dr/planned_absence_sync.dart';
import 'package:dr/planned_absences.dart';
import 'package:dr/planned_absences_runner.dart';
import 'package:dr/utc_date_time.dart';
import 'package:flutter/material.dart';
import 'package:flutter_built_redux/flutter_built_redux.dart';
import 'package:dr/actions/app_actions.dart';
import 'package:intl/intl.dart';
import 'package:responsive_scaffold/responsive_scaffold.dart';

/// The planned absences (#30) and when they are sent.
class PlannedAbsencesPage extends StatefulWidget {
  const PlannedAbsencesPage({super.key});

  @override
  State<PlannedAbsencesPage> createState() => _PlannedAbsencesPageState();
}

class _PlannedAbsencesPageState extends State<PlannedAbsencesPage> {
  PlannedAbsenceTiming? _timing;

  @override
  void initState() {
    super.initState();
    PlannedAbsenceStore.load();
    PlannedAbsenceStore.timing().then((t) {
      if (mounted) setState(() => _timing = t);
    });
  }

  Future<void> _setTiming(PlannedAbsenceTiming timing) async {
    setState(() => _timing = timing);
    await PlannedAbsenceStore.setTiming(timing);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return StoreConnection<AppState, AppActions, _PlanContext>(
      connect: (state) => _PlanContext(
        LessonTimes.resolve(state.settingsState.lessonSchedule),
        state.config?.fullName ?? "",
      ),
      builder: (context, planContext, _) => Scaffold(
        appBar: ResponsiveAppBar(title: Text(tr("Geplante Abwesenheiten"))),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => showPlanAbsenceDialog(
            context,
            date: _nextSchoolDay(),
            lessonTimes: planContext.lessonTimes,
            defaultSignature: planContext.signature,
          ),
          icon: const Icon(Icons.add),
          label: Text(tr("Planen")),
        ),
        body: ValueListenableBuilder<List<PlannedAbsence>>(
          valueListenable: PlannedAbsenceStore.current,
          builder: (context, planned, _) => ListView(
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  tr(
                      "Vorgemerkte Tage liegen als unsichtbare Notiz im Register, so "
                      "kennen sie auch deine anderen Geräte. "
                      "Im Kalender sind die Stunden grau durchgestrichen. Mit "
                      "„Automatisch eintragen“ meldet die App die Abwesenheit "
                      "selbst im Register, sobald die erste Stunde begonnen hat – "
                      "{0}.",
                      [
                        Platform.isWindows
                            ? tr(
                                "dafür muss die App offen sein oder der Hintergrunddienst laufen (Einstellungen → Benachrichtigungen)")
                            : tr("auch wenn die App geschlossen ist")
                      ]),
                  style: theme.textTheme.bodySmall,
                ),
              ),
              if (_timing != null) ...[
                ListTile(
                  title: Text(tr("Wann eintragen")),
                  subtitle: Text(_timingLabel(_timing!)),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      SizedBox(width: 110, child: Text(tr("Versatz"))),
                      Expanded(
                        child: Slider(
                          min: -60,
                          max: 60,
                          divisions: 24,
                          value:
                              _timing!.offsetMinutes.clamp(-60, 60).toDouble(),
                          label: _offsetLabel(_timing!.offsetMinutes),
                          onChanged: (v) => _setTiming(PlannedAbsenceTiming(
                            offsetMinutes: v.round(),
                            randomMinutes: _timing!.randomMinutes,
                          )),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      SizedBox(width: 110, child: Text(tr("Zufällig bis"))),
                      Expanded(
                        child: Slider(
                          min: 0,
                          max: 20,
                          divisions: 20,
                          value: _timing!.randomMinutes.clamp(0, 20).toDouble(),
                          label: tr("{0} min", [_timing!.randomMinutes]),
                          onChanged: (v) => _setTiming(PlannedAbsenceTiming(
                            offsetMinutes: _timing!.offsetMinutes,
                            randomMinutes: v.round(),
                          )),
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(),
              ],
              if (planned.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    tr("Noch nichts geplant. Tippe auf „Planen“ oder im Kalender "
                        "auf einen Tag."),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              for (final absence in planned)
                PlannedAbsenceTile(absence: absence),
            ],
          ),
        ),
      ),
    );
  }
}

String _offsetLabel(int minutes) => minutes == 0
    ? tr("zu Stundenbeginn")
    : minutes > 0
        ? tr("{0} min nach Beginn", [minutes])
        : tr("{0} min vor Beginn", [-minutes]);

String _timingLabel(PlannedAbsenceTiming timing) {
  final base = _offsetLabel(timing.offsetMinutes);
  return timing.randomMinutes == 0
      ? tr("Genau {0} der ersten Stunde", [base.replaceFirst("zu", "zum")])
      : tr("{0} der ersten Stunde, plus zufällig bis zu " "{1} min",
          [base, timing.randomMinutes]);
}

UtcDateTime _nextSchoolDay() {
  var day = UtcDateTime.now().stripTime().add(const Duration(days: 1));
  while (day.weekday > 5) {
    day = day.add(const Duration(days: 1));
  }
  return day;
}

class _PlanContext {
  _PlanContext(this.lessonTimes, this.signature);

  final List<LessonTime> lessonTimes;
  final String signature;

  @override
  bool operator ==(Object other) =>
      other is _PlanContext &&
      other.signature == signature &&
      other.lessonTimes.length == lessonTimes.length;

  @override
  int get hashCode => Object.hash(signature, lessonTimes.length);
}

class PlannedAbsenceTile extends StatelessWidget {
  const PlannedAbsenceTile({required this.absence});

  final PlannedAbsence absence;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = switch (absence.status) {
      PlannedAbsenceStatus.entered => tr("Im Register eingetragen"),
      PlannedAbsenceStatus.failed => absence.isPending
          ? tr("Noch nicht eingetragen ({0}×){1} – nächster Versuch um {2}", [
              absence.attempts,
              absence.lastError == null ? "" : ": ${absence.lastError}",
              DateFormat("HH:mm", dateLocale).format(absence.nextTry),
            ])
          : tr("Eintragen fehlgeschlagen ({0}×)" "{1}", [
              absence.attempts,
              absence.lastError == null ? "" : ": ${absence.lastError}"
            ]),
      PlannedAbsenceStatus.planned => absence.autoEnter
          ? tr("Wird am {0} eingetragen", [
              DateFormat("E d.M. 'um' HH:mm", dateLocale).format(absence.sendAt)
            ])
          : tr("Nur vorgemerkt – wird nicht eingetragen"),
    };
    return Card(
      child: ListTile(
        leading: Icon(
          absence.status == PlannedAbsenceStatus.entered
              ? Icons.check_circle_outline
              : absence.status == PlannedAbsenceStatus.failed
                  ? Icons.error_outline
                  : Icons.event_busy_outlined,
          color: absence.status == PlannedAbsenceStatus.failed
              ? theme.colorScheme.error
              : plannedAbsenceColor,
        ),
        title: Text(
          "${DateFormat("EEEE d. MMMM", dateLocale).format(absence.date)} · "
          "${absence.fromHour == absence.toHour ? tr("{0}. Stunde", [
                  absence.fromHour
                ]) : tr("{0}.–{1}. Stunde", [
                  absence.fromHour,
                  absence.toHour
                ])}",
        ),
        subtitle: Text(
            [absence.reason, status].where((s) => s.isNotEmpty).join("\n")),
        isThreeLine: absence.reason.isNotEmpty,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (absence.status != PlannedAbsenceStatus.entered)
              Tooltip(
                message: tr("Automatisch eintragen"),
                child: Switch(
                  value: absence.autoEnter,
                  onChanged: (v) async {
                    // A new reminder for the other devices (#30).
                    await PlannedAbsenceSync.forget(absence);
                    await PlannedAbsenceStore.replace(absence.copyWith(
                        autoEnter: v, attempts: 0, clearRemote: true));
                    await schedulePlannedAbsenceWakeups();
                  },
                ),
              ),
            IconButton(
              tooltip: tr("Entfernen"),
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                await PlannedAbsenceSync.forget(absence);
                await PlannedAbsenceStore.remove(absence.id);
                await schedulePlannedAbsenceWakeups();
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Grey: planned, not (yet) in the register. The register's own absences are
/// green, orange or red.
const plannedAbsenceColor = Color(0xFF8A8F98);

/// Asks for the lessons and the reason, and plans the absence.
Future<void> showPlanAbsenceDialog(
  BuildContext context, {
  required UtcDateTime date,
  required List<LessonTime> lessonTimes,
  required String defaultSignature,
  int? fromHour,
  int? toHour,
}) async {
  final maxHour = lessonTimes.isEmpty ? 10 : LessonTimes.maxHour(lessonTimes);
  // Nothing can be planned for what is over already: not a past day, and
  // today not a lesson that has begun.
  DateTime lessonStart(UtcDateTime day, int hour) =>
      DateTime(day.year, day.month, day.day).add(Duration(
          minutes:
              LessonTimes.forHour(lessonTimes, hour)?.startMinutes ?? 8 * 60));
  int? firstFutureHour(UtcDateTime day) {
    for (var h = 1; h <= maxHour; h++) {
      if (lessonStart(day, h).isAfter(DateTime.now())) return h;
    }
    return null;
  }

  final today = UtcDateTime.now().stripTime();
  var day = date.stripTime().isBefore(today) ? today : date.stripTime();
  if (firstFutureHour(day) == null) day = day.add(const Duration(days: 1));
  var from = (fromHour ?? 1).clamp(1, maxHour);
  if (lessonStart(day, from).isBefore(DateTime.now())) {
    from = firstFutureHour(day) ?? 1;
  }
  var to = (toHour ?? maxHour).clamp(from, maxHour);
  var autoEnter = true;
  final reason = TextEditingController();
  final signature = TextEditingController(text: defaultSignature);
  final timing = await PlannedAbsenceStore.timing();
  if (!context.mounted) return;

  final ok = await showDialog<bool>(
    context: navigatorKey?.currentContext ?? context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        final start =
            LessonTimes.forHour(lessonTimes, from)?.startMinutes ?? 8 * 60;
        final earliest = DateTime(day.year, day.month, day.day)
            .add(Duration(minutes: start + timing.offsetMinutes));
        final latest = earliest.add(Duration(minutes: timing.randomMinutes));
        final inPast = lessonStart(day, from).isBefore(DateTime.now());
        final canSave = !inPast &&
            (!autoEnter ||
                (reason.text.trim().isNotEmpty &&
                    signature.text.trim().isNotEmpty));
        return AlertDialog(
          title: Text(tr("Abwesenheit planen")),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.event),
                    title: Text(DateFormat("EEEE d. MMMM yyyy", dateLocale)
                        .format(day)),
                    trailing: const Icon(Icons.edit_calendar_outlined),
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: day,
                        firstDate: today,
                        lastDate: DateTime.now().add(const Duration(days: 365)),
                      );
                      if (picked != null) {
                        setState(() => day =
                            UtcDateTime(picked.year, picked.month, picked.day));
                      }
                    },
                  ),
                  Row(
                    children: [
                      Text(tr("Von der ")),
                      DropdownButton<int>(
                        value: from,
                        items: [
                          for (var h = 1; h <= maxHour; h++)
                            DropdownMenuItem(value: h, child: Text("$h.")),
                        ],
                        onChanged: (v) => setState(() {
                          from = v!;
                          if (to < from) to = from;
                        }),
                      ),
                      Text(tr(" bis zur ")),
                      DropdownButton<int>(
                        value: to,
                        items: [
                          for (var h = from; h <= maxHour; h++)
                            DropdownMenuItem(value: h, child: Text("$h.")),
                        ],
                        onChanged: (v) => setState(() => to = v!),
                      ),
                      Text(tr(" Stunde")),
                    ],
                  ),
                  if (inPast)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        tr("Diese Stunde hat schon begonnen. In der "
                            "Vergangenheit lässt sich nichts planen."),
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error),
                      ),
                    ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    value: autoEnter,
                    onChanged: (v) => setState(() => autoEnter = v),
                    title: Text(tr("Automatisch im Register eintragen")),
                    subtitle: Text(autoEnter
                        ? tr("Zwischen {0} und " "{1} Uhr", [
                            DateFormat("HH:mm").format(earliest),
                            DateFormat("HH:mm").format(latest)
                          ])
                        : tr("Nur im Kalender markieren")),
                  ),
                  if (autoEnter) ...[
                    TextField(
                      controller: reason,
                      onChanged: (_) => setState(() {}),
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        labelText: tr("Grund (für das Register)"),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: signature,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        labelText: tr("Unterschrift"),
                        helperText: tr("Wie beim Melden einer Abwesenheit"),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr("Abbrechen")),
            ),
            FilledButton(
              onPressed: canSave ? () => Navigator.pop(context, true) : null,
              child: Text(tr("Planen")),
            ),
          ],
        );
      },
    ),
  );
  if (ok != true) return;
  final start = LessonTimes.forHour(lessonTimes, from)?.startMinutes ?? 8 * 60;
  PlannedAbsenceSync.dirty = true;
  await PlannedAbsenceStore.add(PlannedAbsence(
    id: newPlannedAbsenceId(),
    date: day,
    fromHour: from,
    toHour: to,
    reason: reason.text.trim(),
    signature: signature.text.trim(),
    autoEnter: autoEnter,
    sendAt: timing.sendAt(day, start),
  ));
  await schedulePlannedAbsenceWakeups();
}
