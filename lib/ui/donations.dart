// Copyright (C) 2021 Michael Debertol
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
import 'package:flutter/material.dart';

import 'package:url_launcher/url_launcher.dart';

/// Where support for this fork goes (#31). The original authors' PayPal
/// buttons are gone: they collected for a project this fork is not.
const paypalUrl = "https://www.paypal.me/laurinfeichter";
const revolutUrl = "https://revolut.me/laufish44";

class Donate extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final darkMode = Theme.of(context).brightness == Brightness.dark;
    Widget option({
      required String title,
      required String subtitle,
      required Widget leading,
      required String url,
    }) {
      return Padding(
        padding: const EdgeInsets.only(top: 15.0, left: 10, right: 10),
        child: Card(
          clipBehavior: Clip.hardEdge,
          elevation: 10,
          child: ListTile(
            title: Text(title),
            subtitle: Text(subtitle),
            leading: SizedBox(width: 48, height: 48, child: leading),
            trailing: const Icon(Icons.open_in_new),
            onTap: () => launchUrl(
              Uri.parse(url),
              mode: LaunchMode.externalApplication,
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(tr("Unterstütze die App"))),
      body: ListView(
        children: <Widget>[
          Padding(
            padding: EdgeInsets.only(top: 20, left: 20, right: 20, bottom: 5),
            child: Text(
              tr("Die App ist kostenlos und bleibt es. Wenn sie dir hilft, "
                  "kannst du mir einen Kaffee spendieren – jeder Betrag hilft."),
            ),
          ),
          option(
            title: tr("PayPal"),
            subtitle: tr("paypal.me/laurinfeichter"),
            leading: Image.asset(
              darkMode ? "assets/coffee-white.png" : "assets/coffee-black.png",
            ),
            url: paypalUrl,
          ),
          option(
            title: tr("Revolut"),
            subtitle: tr("revolut.me/laufish44"),
            leading: Image.asset(
              darkMode
                  ? "assets/Sparschwein-white.png"
                  : "assets/Sparschwein-black.png",
            ),
            url: revolutUrl,
          ),
          Padding(
            padding: const EdgeInsets.only(top: 40.0, left: 10, right: 10),
            child: Card(
              clipBehavior: Clip.hardEdge,
              elevation: 10,
              child: ListTile(
                title: Text(tr("Herzliches Dankeschön!")),
                subtitle:
                    Text(tr("Laurin bedankt sich für deine Unterstützung!")),
                leading: Image.asset(
                  darkMode ? "assets/herz-white.png" : "assets/herz-black.png",
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
