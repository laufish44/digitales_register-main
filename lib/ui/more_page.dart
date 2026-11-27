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
import 'package:dr/container/course_materials_container.dart';
import 'package:dr/container/exam_overview_container.dart';
import 'package:dr/container/export_container.dart';
import 'package:dr/extras.dart';
import 'package:dr/middleware/middleware.dart' show showMorePage;
import 'package:dr/ui/about_page.dart';
import 'package:dr/ui/donations.dart';
import 'package:dr/ui/mini_window.dart';
import 'package:dr/ui/planned_absences_page.dart';
import 'package:flutter/material.dart';
import 'package:responsive_scaffold/responsive_scaffold.dart';

/// "Mehr …" (#38): what does not need a place of its own in the sidebar.
class MorePage extends StatelessWidget {
  const MorePage({
    super.key,
    required this.enabledExtras,
    required this.showCertificate,
    required this.showStatistics,
    required this.showSettings,
  });

  final Set<String> enabledExtras;
  final VoidCallback showCertificate, showStatistics, showSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget section(String title) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
          child: Text(
            title,
            style: theme.textTheme.titleSmall
                ?.copyWith(color: theme.colorScheme.secondary),
          ),
        );
    Widget entry({
      required IconData icon,
      required String title,
      String? subtitle,
      required VoidCallback onTap,
    }) =>
        Card(
          child: ListTile(
            leading: Icon(icon),
            title: Text(title),
            subtitle: subtitle == null ? null : Text(subtitle),
            trailing: const Icon(Icons.chevron_right),
            onTap: onTap,
          ),
        );
    bool on(String id) => enabledExtras.contains(id);

    return Scaffold(
      appBar: ResponsiveAppBar(title: Text(tr("Mehr"))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          section(tr("Register")),
          entry(
            icon: Icons.list_alt,
            title: tr("Zeugnis"),
            subtitle: tr("Das Zeugnis des letzten Semesters"),
            onTap: showCertificate,
          ),
          entry(
            icon: Icons.insights,
            title: tr("Statistik"),
            subtitle: tr("Noten und Absenzen nach Stunde, Tag, Fach und Monat"),
            onTap: showStatistics,
          ),
          if (on(extraCourseMaterials))
            entry(
              icon: Icons.folder_copy_outlined,
              title: tr("Lernmaterialien"),
              subtitle: tr("Unterlagen der Lehrer zu ihren Kursen"),
              onTap: () => showMorePage(const CourseMaterialsContainer()),
            ),
          if (on(extraExamOverview))
            entry(
              icon: Icons.timeline_outlined,
              title: tr("Prüfungsübersicht"),
              subtitle: tr("Alle kommenden Tests auf einer Zeitleiste"),
              onTap: () => showMorePage(const ExamOverviewContainer()),
            ),
          if (on(extraPlannedAbsences))
            entry(
              icon: Icons.event_busy_outlined,
              title: tr("Geplante Abwesenheiten"),
              subtitle: tr("Vorgemerkte Tage und wann sie eingetragen werden"),
              onTap: () => showMorePage(const PlannedAbsencesPage()),
            ),
          if (on(extraExport))
            entry(
              icon: Icons.ios_share_outlined,
              title: tr("Daten exportieren"),
              subtitle: tr("Als CSV oder PDF speichern"),
              onTap: () => showMorePage(const ExportContainer()),
            ),
          if (miniWindowSupported)
            entry(
              icon: Icons.picture_in_picture_alt_outlined,
              title: tr("Mini-Fenster"),
              subtitle: tr("Die aktuelle Stunde klein über allen Fenstern "
                  "(Strg+Umschalt+M)"),
              onTap: toggleMiniWindow,
            ),
          section(tr("App")),
          entry(
            icon: Icons.extension_outlined,
            title: tr("Zusatzfunktionen"),
            subtitle: tr("{0} von " "{1} eingeschaltet – in den Einstellungen",
                [extras.where((e) => on(e.id)).length, extras.length]),
            onTap: showSettings,
          ),
          entry(
            icon: Icons.favorite_outline,
            title: tr("Unterstütze die App"),
            subtitle: tr("PayPal oder Revolut"),
            onTap: () => Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => Donate())),
          ),
          entry(
            icon: Icons.info_outline,
            title: tr("Über die App"),
            subtitle: tr("Version, Mitwirkende, Lizenz"),
            onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const AboutPage())),
          ),
        ],
      ),
    );
  }
}
