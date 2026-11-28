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

/// What the calendar's day view shows besides the register's own data: the
/// planned absences of the day (#30) and the notes on its lessons (#29).
library;

import 'package:dr/i18n.dart';
import 'package:built_collection/built_collection.dart';
import 'package:dr/actions/app_actions.dart';
import 'package:dr/app_state.dart';
import 'package:dr/extras.dart';
import 'package:dr/lesson_notes.dart';
import 'package:dr/lesson_times.dart';
import 'package:dr/main.dart' show actions;
import 'package:dr/planned_absence_sync.dart';
import 'package:dr/planned_absences.dart';
import 'package:dr/planned_absences_runner.dart';
import 'package:dr/ui/planned_absences_page.dart';
import 'package:dr/utc_date_time.dart';
import 'package:flutter/material.dart';
import 'package:flutter_built_redux/flutter_built_redux.dart';

class _ExtrasVM {
  _ExtrasVM(this.state);

  final AppState state;

  bool get notesOn => state.settingsState.hasExtra(extraLessonNotes);
  bool get plannedOn => state.settingsState.hasExtra(extraPlannedAbsences);
  BuiltList<String> get notes => state.settingsState.lessonNotes;

  @override
  bool operator ==(Object other) =>
      other is _ExtrasVM &&
      other.notesOn == notesOn &&
      other.plannedOn == plannedOn &&
      identical(other.notes, notes) &&
      identical(other.state.settingsState.lessonSchedule,
          state.settingsState.lessonSchedule);

  @override
  int get hashCode => Object.hash(notesOn, plannedOn, notes);
}

void _saveNotes(List<LessonNote> notes) =>
    actions.settingsActions.setLessonNotes(encodeLessonNotes(notes));

/// Above the lessons of a day: its planned absence and notes, and the buttons
/// to add them.
class CalendarDayExtras extends StatelessWidget {
  const CalendarDayExtras({super.key, required this.date, this.lastHour});

  final UtcDateTime date;

  /// The day's last lesson, the default end of a planned absence.
  final int? lastHour;

  @override
  Widget build(BuildContext context) {
    return StoreConnection<AppState, AppActions, _ExtrasVM>(
      connect: _ExtrasVM.new,
      builder: (context, vm, _) {
        if (!vm.notesOn && !vm.plannedOn) return const SizedBox.shrink();
        final notes = decodeLessonNotes(vm.notes);
        final dayNotes = notes.where((n) => n.isDayNote(date)).toList();
        final theme = Theme.of(context);
        return ValueListenableBuilder<List<PlannedAbsence>>(
          valueListenable: PlannedAbsenceStore.current,
          builder: (context, allPlanned, _) {
            final planned = vm.plannedOn
                ? allPlanned.where((p) => p.isOn(date)).toList()
                : const <PlannedAbsence>[];
            return Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final p in planned)
                    Card(
                      color: plannedAbsenceColor.withValues(alpha: 0.12),
                      child: ListTile(
                        dense: true,
                        leading: const Icon(Icons.event_busy,
                            color: plannedAbsenceColor),
                        title: Text(p.fromHour == p.toHour
                            ? tr("Abwesend geplant: {0}. Stunde", [p.fromHour])
                            : tr("Abwesend geplant: {0}.–{1}. Stunde",
                                [p.fromHour, p.toHour])),
                        subtitle: Text(switch (p.status) {
                          PlannedAbsenceStatus.entered =>
                            tr("Im Register eingetragen"),
                          PlannedAbsenceStatus.failed =>
                            tr("Eintragen fehlgeschlagen"),
                          PlannedAbsenceStatus.planned => p.autoEnter
                              ? tr("Wird automatisch eingetragen")
                              : tr("Nur vorgemerkt"),
                        }),
                        trailing: IconButton(
                          tooltip: tr("Entfernen"),
                          icon: const Icon(Icons.close),
                          onPressed: () async {
                            await PlannedAbsenceSync.forget(p);
                            await PlannedAbsenceStore.remove(p.id);
                            await schedulePlannedAbsenceWakeups();
                          },
                        ),
                      ),
                    ),
                  for (final note in dayNotes)
                    _NoteTile(note: note, all: notes),
                  Wrap(
                    spacing: 8,
                    children: [
                      // Nothing can be planned for a day that is over.
                      if (vm.plannedOn &&
                          planned.isEmpty &&
                          !date.isBefore(UtcDateTime.now().stripTime()))
                        TextButton.icon(
                          icon: const Icon(Icons.event_busy_outlined,
                              color: plannedAbsenceColor),
                          label: Text(tr("Abwesenheit planen")),
                          onPressed: () => showPlanAbsenceDialog(
                            context,
                            date: date,
                            lessonTimes: LessonTimes.resolve(
                                vm.state.settingsState.lessonSchedule),
                            defaultSignature: vm.state.config?.fullName ?? "",
                            toHour: lastHour,
                          ),
                        ),
                      if (vm.notesOn)
                        TextButton.icon(
                          icon: const Icon(Icons.note_add_outlined),
                          label: Text(tr("Notiz für den Tag")),
                          onPressed: () async {
                            final note = await showLessonNoteDialog(
                              context,
                              date: date,
                            );
                            if (note != null) _saveNotes([...notes, note]);
                          },
                        ),
                    ],
                  ),
                  Divider(height: 8, color: theme.dividerColor),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

/// Under one lesson in the day view: its notes and "Notiz".
class LessonNotesStrip extends StatelessWidget {
  const LessonNotesStrip({
    super.key,
    required this.date,
    required this.fromHour,
    required this.toHour,
    required this.subject,
  });

  final UtcDateTime date;
  final int fromHour, toHour;
  final String subject;

  @override
  Widget build(BuildContext context) {
    return StoreConnection<AppState, AppActions, _ExtrasVM>(
      connect: _ExtrasVM.new,
      builder: (context, vm, _) {
        if (!vm.notesOn) return const SizedBox.shrink();
        final notes = decodeLessonNotes(vm.notes);
        final mine = notes
            .where((n) =>
                !n.isDayNote(date) &&
                n.appliesTo(
                    day: date,
                    fromHour: fromHour,
                    toHour: toHour,
                    subject: subject))
            .toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final note in mine) _NoteTile(note: note, all: notes),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                style:
                    TextButton.styleFrom(visualDensity: VisualDensity.compact),
                icon: const Icon(Icons.note_add_outlined, size: 18),
                label: Text(tr("Notiz")),
                onPressed: () async {
                  final note = await showLessonNoteDialog(
                    context,
                    date: date,
                    hour: fromHour,
                    subject: subject,
                  );
                  if (note != null) _saveNotes([...notes, note]);
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class _NoteTile extends StatelessWidget {
  const _NoteTile({required this.note, required this.all});

  final LessonNote note;
  final List<LessonNote> all;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.secondary.withValues(alpha: 0.10),
      child: ListTile(
        dense: true,
        leading: Icon(
          note.recurring ? Icons.repeat : Icons.sticky_note_2_outlined,
          color: theme.colorScheme.secondary,
        ),
        title: Text(note.text),
        subtitle: Text(note.scopeLabel),
        onTap: () async {
          final edited = await showLessonNoteDialog(
            context,
            date: note.date ?? UtcDateTime.now().stripTime(),
            hour: note.hour,
            subject: note.subject,
            existing: note,
          );
          if (edited != null) {
            _saveNotes([for (final n in all) n.id == note.id ? edited : n]);
          }
        },
        trailing: IconButton(
          tooltip: tr("Löschen"),
          icon: const Icon(Icons.delete_outline),
          onPressed: () => _saveNotes([
            for (final n in all)
              if (n.id != note.id) n
          ]),
        ),
      ),
    );
  }
}

enum _NoteScope { once, lesson, subjectWeekday, subject }

/// Asks for a note's text and how often it applies.
///
/// Without [subject] (a note for a whole day) only "once" is possible.
Future<LessonNote?> showLessonNoteDialog(
  BuildContext context, {
  required UtcDateTime date,
  int? hour,
  String? subject,
  LessonNote? existing,
}) async {
  final controller = TextEditingController(text: existing?.text ?? "");
  var scope = existing == null
      ? (hour == null ? _NoteScope.once : _NoteScope.lesson)
      : existing.recurring
          ? (existing.weekday == null
              ? _NoteScope.subject
              : _NoteScope.subjectWeekday)
          : (existing.hour == null ? _NoteScope.once : _NoteScope.lesson);
  final weekdayName = LessonNote.weekdayNames[date.weekday] ?? "";
  return showDialog<LessonNote>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title:
            Text(existing == null ? tr("Neue Notiz") : tr("Notiz bearbeiten")),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: controller,
                autofocus: true,
                maxLines: null,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: tr("zB. prüft jeden Dienstag mündlich"),
                  helperText: tr("Nur im Kalender zu sehen"),
                ),
              ),
              const SizedBox(height: 12),
              RadioGroupFallback<_NoteScope>(
                value: scope,
                onChanged: (v) => setState(() => scope = v),
                options: [
                  if (hour == null) (_NoteScope.once, tr("Nur an diesem Tag")),
                  if (hour != null) (_NoteScope.lesson, tr("Nur diese Stunde")),
                  if (subject != null) ...[
                    (
                      _NoteScope.subjectWeekday,
                      tr("Jede {0}-Stunde am {1}", [subject, weekdayName])
                    ),
                    (_NoteScope.subject, tr("Jede {0}-Stunde", [subject])),
                  ],
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr("Abbrechen")),
          ),
          FilledButton(
            onPressed: controller.text.trim().isEmpty
                ? null
                : () => Navigator.pop(
                      context,
                      LessonNote(
                        id: existing?.id ?? LessonNote.newId(),
                        text: controller.text.trim(),
                        subject: scope == _NoteScope.subject ||
                                scope == _NoteScope.subjectWeekday
                            ? subject
                            : null,
                        weekday: scope == _NoteScope.subjectWeekday
                            ? date.weekday
                            : null,
                        date: scope == _NoteScope.once ||
                                scope == _NoteScope.lesson
                            ? date.stripTime()
                            : null,
                        hour: scope == _NoteScope.lesson ? hour : null,
                      ),
                    ),
            child: Text(tr("Speichern")),
          ),
        ],
      ),
    ),
  );
}

/// A column of radio tiles. (Flutter 3.32's RadioListTile still takes the
/// group value on each tile.)
class RadioGroupFallback<T> extends StatelessWidget {
  const RadioGroupFallback({
    super.key,
    required this.value,
    required this.onChanged,
    required this.options,
  });

  final T value;
  final ValueChanged<T> onChanged;
  final List<(T, String)> options;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (option, label) in options)
          RadioListTile<T>(
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: option,
            groupValue: value,
            title: Text(label),
            onChanged: (v) {
              if (v != null) onChanged(v);
            },
          ),
      ],
    );
  }
}
