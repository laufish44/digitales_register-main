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
import 'package:dr/course_materials.dart';
import 'package:dr/main.dart' show showSnackBar;
import 'package:dr/middleware/middleware.dart'
    show loadCourseMaterials, openCourseMaterial;
import 'package:dr/ui/no_internet.dart';
import 'package:flutter/material.dart';
import 'package:responsive_scaffold/responsive_scaffold.dart';

/// "Lernmaterialien" (#38): the documents and links teachers put into the
/// register for their courses, per subject and topic.
class CourseMaterialsPage extends StatefulWidget {
  const CourseMaterialsPage({super.key, required this.noInternet});

  final bool noInternet;

  @override
  State<CourseMaterialsPage> createState() => _CourseMaterialsPageState();
}

class _CourseMaterialsPageState extends State<CourseMaterialsPage> {
  List<CourseMaterialCourse>? _courses;
  bool _loading = true;
  bool _failed = false;
  final _opening = <int>{};
  String _filter = "";

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    final courses = await loadCourseMaterials();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _failed = courses == null;
      _courses = courses ?? _courses;
    });
  }

  Future<void> _open(CourseMaterialEntry entry) async {
    if (!_opening.add(entry.id)) return;
    setState(() {});
    final ok = await openCourseMaterial(entry);
    if (!mounted) return;
    setState(() => _opening.remove(entry.id));
    if (!ok) {
      showSnackBar(entry.isLink
          ? tr("Der Link konnte nicht geöffnet werden.")
          : tr("Die Datei konnte nicht geladen werden."));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final courses = (_courses ?? const <CourseMaterialCourse>[])
        .where((c) =>
            _filter.isEmpty ||
            c.source.subjectName.toLowerCase().contains(_filter) ||
            c.topics.any((t) =>
                t.title.toLowerCase().contains(_filter) ||
                t.entries.any(
                    (e) => e.displayTitle.toLowerCase().contains(_filter))))
        .toList();
    Widget body;
    if (_courses == null && _loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_courses == null && (widget.noInternet || _failed)) {
      body = const NoInternet();
    } else if (courses.isEmpty) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _filter.isEmpty
                ? tr(
                    "Deine Lehrer haben noch keine Lernmaterialien hochgeladen.")
                : tr("Nichts gefunden."),
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium,
          ),
        ),
      );
    } else {
      body = ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          for (final course in courses)
            Card(
              clipBehavior: Clip.antiAlias,
              child: ExpansionTile(
                leading: const Icon(Icons.folder_outlined),
                title: Text(course.source.subjectName.isEmpty
                    ? course.title
                    : course.source.subjectName),
                subtitle: Text(
                  [
                    if (course.title.isNotEmpty &&
                        course.title != course.source.subjectName)
                      course.title,
                    course.entryCount == 1
                        ? tr("1 Eintrag")
                        : tr("{0} Einträge", [course.entryCount]),
                  ].join(" · "),
                ),
                children: [
                  for (final topic in course.topics) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          topic.displayTitle,
                          style: theme.textTheme.titleSmall
                              ?.copyWith(color: theme.colorScheme.secondary),
                        ),
                      ),
                    ),
                    for (final entry in topic.entries)
                      ListTile(
                        dense: true,
                        leading: _opening.contains(entry.id)
                            ? const SizedBox(
                                width: 24,
                                height: 24,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Icon(entry.isLink
                                ? Icons.link
                                : Icons.insert_drive_file_outlined),
                        title: Text(entry.displayTitle),
                        subtitle: entry.isLink || entry.originalName.isEmpty
                            ? null
                            : Text(entry.originalName),
                        onTap: () => _open(entry),
                      ),
                  ],
                ],
              ),
            ),
        ],
      );
    }
    return Scaffold(
      appBar: ResponsiveAppBar(
        title: Text(tr("Lernmaterialien")),
        actions: [
          IconButton(
            tooltip: tr("Neu laden"),
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_loading && _courses != null) const LinearProgressIndicator(),
          if (_courses?.isNotEmpty ?? false)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: TextField(
                decoration: InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: tr("Fach, Thema oder Datei suchen"),
                  isDense: true,
                ),
                onChanged: (value) =>
                    setState(() => _filter = value.trim().toLowerCase()),
              ),
            ),
          Expanded(child: body),
        ],
      ),
    );
  }
}
