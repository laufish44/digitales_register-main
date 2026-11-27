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

/// Optional features (#38).
///
/// Many of them come from the fork by Tobias Bucci
/// (github.com/Tobias-Bucci/digitales_register). Not everybody needs them, so
/// each can be switched on or off under Einstellungen → Zusatzfunktionen; the
/// pages among them sit behind "Mehr …" in the sidebar, which keeps the
/// sidebar short.
library;

import 'package:dr/i18n.dart';
import 'package:dr/app_state.dart';
import 'package:flutter/material.dart';

class Extra {
  const Extra({
    required this.id,
    required String name,
    required String description,
    required this.icon,
    this.isPage = false,
    this.fromFork = false,
  })  : _name = name,
        _description = description;

  /// Stored in [SettingsState.enabledExtras]; must stay stable.
  final String id;
  final String _name, _description;
  String get name => tr(_name);
  String get description => tr(_description);
  final IconData icon;

  /// Opens a page of its own, listed under "Mehr …".
  final bool isPage;

  /// Taken over from Tobias Bucci's fork.
  final bool fromFork;
}

const extraCourseMaterials = "courseMaterials";
const extraExamOverview = "examOverview";
const extraExport = "export";
const extraExamReminders = "examReminders";
const extraMensaReminder = "mensaReminder";
const extraPlannedAbsences = "plannedAbsences";
const extraLessonNotes = "lessonNotes";

const extras = <Extra>[
  Extra(
    id: extraCourseMaterials,
    name: "Lernmaterialien",
    description: "Die Unterlagen, die Lehrer im Register zu ihren Kursen "
        "hochladen, nach Fach und Thema",
    icon: Icons.folder_copy_outlined,
    isPage: true,
    fromFork: true,
  ),
  Extra(
    id: extraExamOverview,
    name: "Prüfungsübersicht",
    description: "Alle kommenden Tests und Schularbeiten als Zeitleiste, "
        "nach Wochen geordnet",
    icon: Icons.timeline_outlined,
    isPage: true,
    fromFork: true,
  ),
  Extra(
    id: extraExport,
    name: "Daten exportieren",
    description: "Noten, Absenzen, Prüfungen, Hausaufgaben und Mitteilungen "
        "als CSV oder PDF speichern",
    icon: Icons.ios_share_outlined,
    isPage: true,
    fromFork: true,
  ),
  Extra(
    id: extraPlannedAbsences,
    name: "Geplante Abwesenheiten",
    description: "Tage im Kalender als abwesend vormerken und die Absenz "
        "auf Wunsch zur ersten Stunde selbst eintragen lassen",
    icon: Icons.event_busy_outlined,
  ),
  Extra(
    id: extraLessonNotes,
    name: "Notizen zu Stunden",
    description: "Eigene Notizen zu einem Fach oder einer Stunde, nur im "
        "Kalender zu sehen",
    icon: Icons.edit_note_outlined,
  ),
  Extra(
    id: extraExamReminders,
    name: "Erinnerung vor Prüfungen",
    description: "Eine Benachrichtigung am Abend vor jedem Test, zu einer "
        "Uhrzeit deiner Wahl",
    icon: Icons.alarm_outlined,
    fromFork: true,
  ),
  Extra(
    id: extraMensaReminder,
    name: "Mensa-Erinnerung",
    description: "Erinnert an den gewählten Tagen ans Anmelden für die Mensa",
    icon: Icons.restaurant_outlined,
    fromFork: true,
  ),
];

// The app lock is not in this list: it belongs to one device
// (SettingsState.appLockEnabled), while these travel with the settings.

extension ExtrasOfSettings on SettingsState {
  bool hasExtra(String id) => enabledExtras.contains(id);
}
