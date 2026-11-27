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

/// Lists the texts of lib/ that lib/i18n/en.dart and lib/i18n/it.dart do not
/// translate yet (#35).
///
/// The keys are the German texts passed to tr(), plus the German texts kept
/// in fields and translated where they are read: the arguments `name:` and
/// `description:` of the catalogues (themes, widgets, extras) and the values
/// of the `…De` tables.
///
///     flutter pub run tool/i18n_check.dart [--json missing.json]
///
/// Exits with 1 when something is missing.
library;

import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/features.dart';
import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

String? valueOf(Expression e) {
  if (e is SimpleStringLiteral) return e.value;
  if (e is AdjacentStrings) {
    final parts = e.strings.map(valueOf).toList();
    return parts.contains(null) ? null : parts.join();
  }
  return null;
}

class Collector extends RecursiveAstVisitor<void> {
  Collector(this.path);

  final String path;
  final keys = <String>{};
  final problems = <String>[];

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.name == 'tr' &&
        node.target == null &&
        node.argumentList.arguments.isNotEmpty) {
      final first = node.argumentList.arguments.first;
      final value = valueOf(first);
      if (value != null) {
        keys.add(value);
      } else if (first is StringLiteral) {
        problems.add('$path: interpolation inside tr(): ${first.toSource()}');
      }
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitNamedExpression(NamedExpression node) {
    final name = node.name.label.name;
    final parent = node.parent?.parent;
    if ((name == 'name' || name == 'description') &&
        parent is InstanceCreationExpression) {
      final type = parent.constructorName.type.name2.lexeme;
      if (const {'Extra', 'DashboardWidgetType', 'AppThemePreset'}
          .contains(type)) {
        final value = valueOf(node.expression);
        if (value != null) keys.add(value);
      }
    }
    super.visitNamedExpression(node);
  }

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    if (node.name.lexeme.endsWith('De')) {
      final init = node.initializer;
      if (init is ListLiteral) {
        for (final e in init.elements.whereType<Expression>()) {
          final v = valueOf(e);
          if (v != null) keys.add(v);
        }
      } else if (init is SetOrMapLiteral) {
        for (final e in init.elements.whereType<MapLiteralEntry>()) {
          final v = valueOf(e.value);
          if (v != null) keys.add(v);
        }
      }
    }
    super.visitVariableDeclaration(node);
  }
}

/// The keys of `const xx = <String, String>{…}`.
Set<String> tableKeys(String path) {
  final unit = parseFile(
          path: File(path).absolute.path,
          featureSet: FeatureSet.latestLanguageVersion())
      .unit;
  final keys = <String>{};
  unit.accept(_TableVisitor(keys));
  return keys;
}

class _TableVisitor extends RecursiveAstVisitor<void> {
  _TableVisitor(this.keys);
  final Set<String> keys;

  @override
  void visitMapLiteralEntry(MapLiteralEntry node) {
    final v = valueOf(node.key);
    if (v != null) keys.add(v);
  }
}

/// Texts that are kept in data and translated where shown, but are not in
/// any of the places the collector looks.
const extraKeys = <String>[
  "1. Semester",
  "2. Semester",
  "Beide Semester",
  "Weihnachtsferien",
  "Semesterferien",
  "Osterferien",
  "Allerheiligenferien",
  "Faschingsferien",
  "Sommerferien",
  "Maria Empfängnis",
  "Tag der Republik",
  "Tag der Arbeit",
  "Schulsamstag",
  "Zusätzlicher Schultag",
  "Pfingstmontag",
  "Allerheiligen",
  "Winterferien",
  "Staatsfeiertag",
  "Verbesserungsvorschlag",
  "Fehler melden",
];

void main(List<String> args) {
  final keys = <String>{...extraKeys};
  final problems = <String>[];
  for (final file in Directory('lib').listSync(recursive: true)) {
    if (file is! File || !file.path.endsWith('.dart')) continue;
    final p = file.path.replaceAll('\\', '/');
    if (p.endsWith('.g.dart') || p.contains('lib/i18n/')) continue;
    final unit = parseFile(
            path: file.absolute.path,
            featureSet: FeatureSet.latestLanguageVersion())
        .unit;
    final collector = Collector(p);
    unit.accept(collector);
    keys.addAll(collector.keys);
    problems.addAll(collector.problems);
  }
  keys.removeWhere((k) => k.trim().isEmpty);

  var missing = false;
  final report = <String, List<String>>{};
  for (final language in ['en', 'it']) {
    final have = tableKeys('lib/i18n/$language.dart');
    final absent = keys.where((k) => !have.contains(k)).toList()..sort();
    final unused = have.where((k) => !keys.contains(k)).toList()..sort();
    report[language] = absent;
    stdout.writeln('$language: ${have.length} translated, ${absent.length} '
        'missing, ${unused.length} unused');
    if (absent.isNotEmpty) missing = true;
  }
  for (final p in problems) {
    stdout.writeln(p);
  }
  final jsonAt = args.indexOf('--json');
  if (jsonAt != -1 && jsonAt + 1 < args.length) {
    File(args[jsonAt + 1])
        .writeAsStringSync(const JsonEncoder.withIndent('  ').convert({
      'all': (keys.toList()..sort()),
      ...report,
    }));
  }
  exitCode = missing ? 1 : 0;
}
