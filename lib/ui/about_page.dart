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
import 'package:dr/fork_info.dart';
import 'package:dr/util.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Who made this app (#38: "den Creator in die Mentions").
class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget person({
      required String name,
      required String role,
      String? url,
      IconData icon = Icons.person_outline,
    }) =>
        ListTile(
          leading: CircleAvatar(child: Icon(icon)),
          title: Text(name),
          subtitle: Text(role),
          trailing: url == null ? null : const Icon(Icons.open_in_new),
          onTap: url == null
              ? null
              : () => launchUrl(Uri.parse(url),
                  mode: LaunchMode.externalApplication),
        );
    return Scaffold(
      appBar: AppBar(title: Text(tr("Über die App"))),
      body: ListView(
        children: [
          const SizedBox(height: 16),
          Center(
            child: SizedBox(
              width: 96,
              child: Image.asset("assets/transparent.png"),
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: Text(forkDisplayName, style: theme.textTheme.headlineSmall),
          ),
          Center(child: Text(tr("Version {0}", [appVersion]))),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              tr("Ein inoffizieller Client für das Digitale Register. Er spricht "
                  "nur mit dem Register deiner Schule – es gibt keinen Server "
                  "dazwischen."),
              style: theme.textTheme.bodyMedium,
            ),
          ),
          const Divider(height: 32),
          person(
            name: forkAuthor,
            role: tr("Entwickelt diese Version weiter"),
            url: sourceUrl,
            icon: Icons.code,
          ),
          person(
            name: forkContributorName,
            role: tr(
                "Eigener Fork – viele Funktionen von Version 10 (Glas-Design, "
                "Lernmaterialien, Archiv, Antworten, Export, Erinnerungen, "
                "App-Sperre) stammen daher"),
            url: forkContributorUrl,
            icon: Icons.call_split,
          ),
          person(
            name: tr("{0} & Simon Wachtler", [upstreamName]),
            role: tr("Haben die ursprüngliche App geschrieben"),
            url: upstreamUrl,
            icon: Icons.history_edu_outlined,
          ),
          const Divider(height: 32),
          ListTile(
            leading: const Icon(Icons.gavel_outlined),
            title: Text(tr("Lizenz")),
            subtitle: Text(tr("GNU General Public License v3")),
            onTap: () => showLicensePage(
              context: context,
              applicationName: forkDisplayName,
              applicationVersion: appVersion,
              applicationLegalese: forkLegalese,
            ),
          ),
        ],
      ),
    );
  }
}
