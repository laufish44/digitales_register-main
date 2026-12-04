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

/// The settings sections added in 10.0.0: language (#35), the optional
/// features (#38) and the app lock.
library;

import 'package:built_collection/built_collection.dart';
import 'package:dr/app_state.dart';
import 'package:dr/extras.dart';
import 'package:dr/i18n.dart';
import 'package:dr/main.dart' show actions, showSnackBar;
import 'package:dr/ui/app_lock.dart';
import 'package:flutter/material.dart';

String _formatMinutes(int minutes) =>
    "${(minutes ~/ 60).toString().padLeft(2, "0")}:"
    "${(minutes % 60).toString().padLeft(2, "0")}";

Widget _heading(BuildContext context, String text, [String? subtitle]) =>
    ListTile(
      title: Text(text, style: Theme.of(context).textTheme.headlineSmall),
      subtitle: subtitle == null ? null : Text(subtitle),
    );

class LanguageSettings extends StatelessWidget {
  const LanguageSettings({super.key, required this.settings});

  final SettingsState settings;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _heading(context, tr("Sprache")),
        ListTile(
          leading: const Icon(Icons.translate),
          title: Text(tr("Sprache der App")),
          trailing: ValueListenableBuilder<String>(
            valueListenable: languageSetting,
            builder: (context, setting, _) => DropdownButton<String>(
              value: setting,
              items: [
                for (final entry in appLanguageNames.entries)
                  DropdownMenuItem(
                    value: entry.key,
                    // Each language in its own name, so it can be found
                    // whatever the app speaks right now.
                    // "Wie das Gerät (English)": which one that is (#41).
                    child: Text(entry.key == "system"
                        ? "${tr(entry.value)} "
                            "(${appLanguageNames[resolveLanguage("system")]})"
                        : entry.value),
                  ),
              ],
              onChanged: (value) {
                if (value != null) {
                  actions.settingsActions.setAppLanguage(value);
                }
              },
            ),
          ),
        ),
        SwitchListTile.adaptive(
          secondary: const Icon(Icons.sync_alt),
          title: Text(tr("Auch die Sprache im Register umstellen")),
          subtitle: Text(tr(
              "Dann kommen auch die Texte des Registers (Benachrichtigungen, "
              "Fächer) in dieser Sprache, soweit die Schule sie übersetzt hat")),
          value: settings.syncRegisterLanguage,
          onChanged: actions.settingsActions.setSyncRegisterLanguage.call,
        ),
      ],
    );
  }
}

class ExtrasSettings extends StatelessWidget {
  const ExtrasSettings({super.key, required this.settings});

  final SettingsState settings;

  Future<void> _pickTime(
    BuildContext context,
    int minutes,
    String help,
    void Function(int) onPicked,
  ) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
      helpText: help,
    );
    if (picked != null) onPicked(picked.hour * 60 + picked.minute);
  }

  @override
  Widget build(BuildContext context) {
    const weekdays = ["Mo", "Di", "Mi", "Do", "Fr", "Sa"];
    return Column(
      children: [
        _heading(
          context,
          tr("Zusatzfunktionen"),
          tr("Was nicht jeder braucht. Seiten davon findest du unter „Mehr …“."),
        ),
        for (final extra in extras) ...[
          SwitchListTile.adaptive(
            secondary: Icon(extra.icon),
            title: Text(extra.name),
            subtitle: Text(extra.fromFork
                ? tr("{0} · aus dem Fork von Tobias Bucci", [extra.description])
                : extra.description),
            value: settings.hasExtra(extra.id),
            onChanged: (value) => actions.settingsActions
                .setExtraEnabled(MapEntry(extra.id, value)),
          ),
          if (extra.id == extraExamReminders &&
              settings.hasExtra(extraExamReminders))
            ListTile(
              contentPadding: const EdgeInsets.only(left: 72, right: 16),
              title: Text(tr("Uhrzeit am Vorabend")),
              subtitle: Text(_formatMinutes(settings.examReminderMinutes)),
              trailing: const Icon(Icons.schedule),
              onTap: () => _pickTime(
                context,
                settings.examReminderMinutes,
                tr("Erinnerung vor Prüfungen"),
                actions.settingsActions.setExamReminderMinutes.call,
              ),
            ),
          if (extra.id == extraMensaReminder &&
              settings.hasExtra(extraMensaReminder)) ...[
            ListTile(
              contentPadding: const EdgeInsets.only(left: 72, right: 16),
              title: Text(tr("Uhrzeit")),
              subtitle: Text(_formatMinutes(settings.mensaReminderMinutes)),
              trailing: const Icon(Icons.schedule),
              onTap: () => _pickTime(
                context,
                settings.mensaReminderMinutes,
                tr("Mensa-Erinnerung"),
                actions.settingsActions.setMensaReminderMinutes.call,
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 72, right: 16, bottom: 8),
              child: Wrap(
                spacing: 6,
                children: [
                  for (var d = 1; d <= 6; d++)
                    FilterChip(
                      label: Text(weekdays[d - 1]),
                      selected: settings.mensaReminderWeekdays.contains(d),
                      onSelected: (on) {
                        final days = settings.mensaReminderWeekdays.toSet();
                        on ? days.add(d) : days.remove(d);
                        actions.settingsActions
                            .setMensaReminderWeekdays(BuiltList(days));
                      },
                    ),
                ],
              ),
            ),
          ],
        ],
      ],
    );
  }
}

class AppLockSettings extends StatelessWidget {
  const AppLockSettings({super.key, required this.settings});

  final SettingsState settings;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _heading(context, tr("App-Sperre")),
        SwitchListTile.adaptive(
          secondary: const Icon(Icons.lock_outline),
          title: Text(tr("Mit Fingerabdruck, Gesicht oder Windows Hello")),
          subtitle: Text(
              tr("Beim Öffnen und nach einer Minute im Hintergrund – nur auf "
                  "diesem Gerät")),
          value: settings.appLockEnabled,
          onChanged: (value) async {
            if (!value) {
              actions.settingsActions.setAppLockEnabled(false);
              return;
            }
            final reason = await AppLock.unavailableReason();
            if (reason != null) {
              showSnackBar(reason);
              return;
            }
            // Only switch it on once it has worked once.
            if (await AppLock.authenticate()) {
              AppLock.skipNextLock = true;
              actions.settingsActions.setAppLockEnabled(true);
            } else {
              showSnackBar(tr("Die Entsperrung hat nicht geklappt."));
            }
          },
        ),
      ],
    );
  }
}
