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

/// German, English and Italian (#35).
///
/// The app was written in German, and German stays the source: every text is
/// written as before and passed through [tr], which looks it up in the table
/// of the chosen language and falls back to the German text. Interpolated
/// values become `{0}`, `{1}`, … in the key:
///
/// ```dart
/// tr("Noch {0} Tage", [days])
/// ```
///
/// The tables are lib/i18n/en.dart and lib/i18n/it.dart; `tool/i18n_check.dart`
/// lists the keys that are missing in them.
library;

import 'dart:io' show Platform;
import 'dart:ui' show PlatformDispatcher;

import 'package:dr/i18n/en.dart';
import 'package:dr/i18n/it.dart';
import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

const supportedLanguages = ["de", "en", "it"];

/// What the settings offer; "system" follows the device.
const appLanguageNames = {
  "system": "Wie das Gerät",
  "de": "Deutsch",
  "en": "English",
  "it": "Italiano",
};

var _language = "de";

/// "de", "en" or "it".
String get currentLanguage => _language;

/// For `DateFormat(…, dateLocale)`.
String get dateLocale => _language;

Map<String, String> _table = const {};

/// [setting] as stored ("system", "de", …) to the language in use.
///
/// "Wie das Gerät" (#41) takes the first supported language of the device's
/// list, not only the first entry. When Flutter knows no language yet (on
/// Windows the list can be empty at start, and is empty for good when the
/// Windows language list is), the system's own locale name decides.
String resolveLanguage(String setting, {List<String>? device}) {
  if (supportedLanguages.contains(setting)) return setting;
  final languages = device ??
      [
        for (final l in PlatformDispatcher.instance.locales) l.languageCode,
        _platformLanguage(),
      ];
  for (final l in languages) {
    final code = l.toLowerCase();
    if (supportedLanguages.contains(code)) return code;
  }
  return "de";
}

/// "en" from "en-US" or "en_US.UTF-8"; empty when unknown.
String _platformLanguage() {
  try {
    return Platform.localeName.split(RegExp("[-_.]")).first;
  } catch (_) {
    return "";
  }
}

/// Follows the device when its language changes, or when Windows reports it
/// only after the start, while "Wie das Gerät" is chosen.
void followDeviceLanguage() => WidgetsBinding.instance
    .addObserver(_DeviceLanguageObserver());

class _DeviceLanguageObserver with WidgetsBindingObserver {
  @override
  void didChangeLocales(List<Locale>? locales) {
    if (languageSetting.value != "system") return;
    if (applyLanguage("system")) rebuildAllWidgets();
  }
}

/// Switches the language for everything formatted from now on. Returns true
/// when it changed.
bool applyLanguage(String setting) {
  final language = resolveLanguage(setting);
  if (language == _language && _table.isNotEmpty == (language != "de")) {
    return false;
  }
  _language = language;
  _table = switch (language) {
    "en" => en,
    "it" => it,
    _ => const {},
  };
  Intl.defaultLocale = language;
  return true;
}

/// The background isolates have no store; the app leaves the setting here.
const _prefsKey = "app_language";

/// The setting as chosen ("system", "de", …). The source of truth: it belongs
/// to the device, and it has to be known before the stored state is loaded.
final languageSetting = ValueNotifier<String>("system");

Future<void> rememberLanguage(String setting) async {
  languageSetting.value = setting;
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(_prefsKey, setting);
}

Future<void> applyRememberedLanguage() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    languageSetting.value = prefs.getString(_prefsKey) ?? "system";
    applyLanguage(languageSetting.value);
  } catch (_) {
    applyLanguage("system");
  }
}

/// [german] in the current language, with `{0}`, `{1}`, … replaced by [args].
String tr(String german, [List<Object?> args = const []]) {
  var text = _table[german] ?? german;
  for (var i = 0; i < args.length; i++) {
    text = text.replaceAll("{$i}", "${args[i] ?? ""}");
  }
  return text;
}

/// After a change of language: build every widget again, so the texts that
/// went through [tr] are looked up anew. Navigation and state stay as they
/// are.
void rebuildAllWidgets() {
  void visit(Element element) {
    element.markNeedsBuild();
    element.visitChildren(visit);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(visit);
}
