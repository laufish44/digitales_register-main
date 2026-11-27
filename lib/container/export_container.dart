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
import 'package:dr/actions/app_actions.dart';
import 'package:dr/app_state.dart';
import 'package:dr/export.dart';
import 'package:dr/file_actions.dart';
import 'package:dr/main.dart' show showSnackBar;
import 'package:flutter/material.dart';
import 'package:flutter_built_redux/flutter_built_redux.dart';
import 'package:responsive_scaffold/responsive_scaffold.dart';

class ExportContainer extends StatelessWidget {
  const ExportContainer({super.key});

  @override
  Widget build(BuildContext context) {
    return StoreConnection<AppState, AppActions, AppState>(
      connect: (state) => state,
      builder: (context, state, actions) => ExportPage(
        state: state,
        loadMissing: () {
          actions.gradesActions.load(state.gradesState.semester);
          actions.absencesActions.load();
          actions.messagesActions.load();
        },
      ),
    );
  }
}

class ExportPage extends StatefulWidget {
  const ExportPage({super.key, required this.state, required this.loadMissing});

  final AppState state;
  final VoidCallback loadMissing;

  @override
  State<ExportPage> createState() => _ExportPageState();
}

class _ExportPageState extends State<ExportPage> {
  final _selected = {ExportCategory.grades, ExportCategory.absences};
  var _format = ExportFormat.pdf;
  var _busy = false;

  @override
  void initState() {
    super.initState();
    // What the export needs, in case those pages were never opened.
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.loadMissing());
  }

  Future<void> _export() async {
    setState(() => _busy = true);
    try {
      final (path, name) = await writeExport(widget.state, _selected, _format);
      final result = await saveFileAs(path, suggestedName: name);
      if (result.message != null) showSnackBar(result.message!);
    } catch (e) {
      showSnackBar(tr("Der Export ist fehlgeschlagen."));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final counts = exportCounts(widget.state);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: ResponsiveAppBar(title: Text(tr("Daten exportieren"))),
      body: ListView(
        padding: const EdgeInsets.all(8),
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              tr("Exportiert wird, was die App geladen hat. Für einen vollständigen "
                  "Stundenplan lädt die App das Schuljahr nach dem Anmelden "
                  "(Einstellungen → Ganzen Kalender laden)."),
              style: theme.textTheme.bodySmall,
            ),
          ),
          for (final category in ExportCategory.values)
            CheckboxListTile(
              value: _selected.contains(category),
              title: Text(category.label),
              subtitle: Text(counts[category] == 1
                  ? tr("1 Eintrag")
                  : tr("{0} Einträge", [counts[category]])),
              onChanged: (value) => setState(() => value == true
                  ? _selected.add(category)
                  : _selected.remove(category)),
            ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.all(8),
            child: SegmentedButton<ExportFormat>(
              segments: [
                ButtonSegment(
                  value: ExportFormat.pdf,
                  label: Text(tr("PDF")),
                  icon: Icon(Icons.picture_as_pdf_outlined),
                ),
                ButtonSegment(
                  value: ExportFormat.csv,
                  label: Text(tr("CSV (Excel)")),
                  icon: Icon(Icons.table_chart_outlined),
                ),
              ],
              selected: {_format},
              onSelectionChanged: (s) => setState(() => _format = s.first),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              _format == ExportFormat.pdf
                  ? tr("Ein PDF mit einer Tabelle pro Bereich.")
                  : _selected.length > 1
                      ? tr(
                          "Eine CSV-Datei pro Bereich, zusammen in einer ZIP-Datei.")
                      : tr("Eine CSV-Datei, mit Strichpunkten getrennt."),
              style: theme.textTheme.bodySmall,
            ),
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.all(8),
            child: FilledButton.icon(
              onPressed: _selected.isEmpty || _busy ? null : _export,
              icon: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_alt),
              label: Text(
                  hasSaveAsDialog ? tr("Speichern unter …") : tr("Teilen …")),
            ),
          ),
        ],
      ),
    );
  }
}
