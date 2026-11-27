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
import 'package:dr/stats.dart';
import 'package:dr/utc_date_time.dart';
import 'package:dr/util.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:responsive_scaffold/responsive_scaffold.dart';

/// "Prüfungsübersicht" (#38, after the exam timeline of Tobias Bucci's
/// fork): every test ahead, grouped by week, busy weeks flagged.
class ExamOverviewPage extends StatelessWidget {
  const ExamOverviewPage({
    super.key,
    required this.exams,
    required this.now,
    required this.busyWeeks,
    required this.subjectColors,
    required this.onOpenDay,
  });

  final List<UpcomingExam> exams;
  final UtcDateTime now;
  final Map<UtcDateTime, int> busyWeeks;
  final Map<String, Color> subjectColors;
  final void Function(UtcDateTime day) onOpenDay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final byWeek = <UtcDateTime, List<UpcomingExam>>{};
    for (final exam in exams) {
      final day = UtcDateTime(
          exam.deadline.year, exam.deadline.month, exam.deadline.day);
      byWeek.putIfAbsent(toMonday(day), () => []).add(exam);
    }
    final weeks = byWeek.keys.toList()..sort();
    final dayFormat = DateFormat("EEE d.M.", dateLocale);

    return Scaffold(
      appBar: ResponsiveAppBar(title: Text(tr("Prüfungsübersicht"))),
      body: exams.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  tr("Keine Prüfungen in Sicht. Öffne den Kalender, damit die App "
                      "auch weiter entfernte Wochen kennt."),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium,
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Text(
                    exams.length == 1
                        ? tr("1 Prüfung in den nächsten Monaten")
                        : tr("{0} Prüfungen in den nächsten Monaten",
                            [exams.length]),
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                for (final monday in weeks) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
                    child: Row(
                      children: [
                        Text(
                          tr("KW {0} · " "{1}–" "{2}", [
                            ExamDensity.weekNumber(monday),
                            DateFormat("d.M.", dateLocale).format(monday),
                            DateFormat("d.M.", dateLocale)
                                .format(monday.add(const Duration(days: 6)))
                          ]),
                          style: theme.textTheme.titleSmall
                              ?.copyWith(color: theme.colorScheme.secondary),
                        ),
                        const SizedBox(width: 8),
                        if ((busyWeeks[monday] ?? 0) > 0)
                          Chip(
                            visualDensity: VisualDensity.compact,
                            avatar: const Icon(Icons.local_fire_department,
                                size: 16, color: Colors.white),
                            backgroundColor: Colors.red.shade400,
                            label: Text(
                              tr("{0} Tests", [busyWeeks[monday]]),
                              style: const TextStyle(color: Colors.white),
                            ),
                          ),
                      ],
                    ),
                  ),
                  for (final exam in byWeek[monday]!)
                    _ExamTile(
                      exam: exam,
                      now: now,
                      dayLabel: dayFormat.format(exam.deadline),
                      color: subjectColors[exam.subject] ?? Colors.red,
                      onTap: () => onOpenDay(UtcDateTime(exam.deadline.year,
                          exam.deadline.month, exam.deadline.day)),
                    ),
                ],
              ],
            ),
    );
  }
}

class _ExamTile extends StatelessWidget {
  const _ExamTile({
    required this.exam,
    required this.now,
    required this.dayLabel,
    required this.color,
    required this.onTap,
  });

  final UpcomingExam exam;
  final UtcDateTime now;
  final String dayLabel;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final days = exam.daysFrom(now);
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Colors.red.withValues(alpha: 0.6)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                width: 52,
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  children: [
                    Text(
                      days <= 0 ? "!" : "$days",
                      style: theme.textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    Text(
                      days == 1 ? tr("Tag") : tr("Tage"),
                      style: theme.textTheme.labelSmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      exam.subject.isEmpty ? exam.name : exam.subject,
                      style: theme.textTheme.titleMedium,
                    ),
                    if (exam.subject.isNotEmpty && exam.name.isNotEmpty)
                      Text(exam.name),
                    if (exam.typeName.isNotEmpty && exam.typeName != exam.name)
                      Text(exam.typeName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(dayLabel, style: theme.textTheme.labelLarge),
                  Text(exam.countdownLabel(now),
                      style: theme.textTheme.bodySmall),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
