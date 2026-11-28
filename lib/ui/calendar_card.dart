// Copyright (C) 2021 Michael Debertol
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
import 'package:built_collection/built_collection.dart';
import 'package:dr/app_state.dart';
import 'package:dr/data.dart';
import 'package:dr/lesson_times.dart';
import 'package:dr/stats.dart';
import 'package:dr/ui/animated_linear_progress_indicator.dart';
import 'package:dr/ui/attachment_actions.dart';
import 'package:dr/ui/teacher_attachment.dart';
import 'package:dr/utc_date_time.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

typedef SubmissionCallback = void Function(LessonContentSubmission submission);

/// How an absence is shown in the calendar.
class AbsenceStyle {
  const AbsenceStyle({
    required this.color,
    required this.icon,
    required this.label,
  });

  final Color color;
  final IconData icon;
  final String label;
}

/// The colour, icon and wording for a lesson's absence state.
///
/// Returns null when there is nothing to show.
AbsenceStyle? absenceStyle(BuildContext context, AbsenceMark mark) {
  switch (mark) {
    case AbsenceMark.none:
      return null;
    case AbsenceMark.announced:
      return AbsenceStyle(
        color: Colors.green,
        icon: Icons.event_busy,
        label: tr("Vorentschuldigt"),
      );
    case AbsenceMark.justified:
      return AbsenceStyle(
        color: Colors.green,
        icon: Icons.check_circle_outline,
        label: tr("Absenz, entschuldigt"),
      );
    case AbsenceMark.pending:
      return AbsenceStyle(
        color: Colors.orange.shade800,
        icon: Icons.schedule,
        label: tr("Absenz, noch nicht entschuldigt"),
      );
    case AbsenceMark.notJustified:
      return AbsenceStyle(
        color: Theme.of(context).colorScheme.error,
        icon: Icons.error_outline,
        label: tr("Absenz, nicht entschuldigt"),
      );
  }
}

class CalendarCard extends StatelessWidget {
  final CalendarHour hour;
  final SubjectTheme theme;
  final bool selected;
  final SubmissionCallback onOpenFile;

  /// When the lessons run, from the settings.
  final List<LessonTime> lessonTimes;
  final SubmissionCallback? onSaveFileAs;
  final SubmissionCallback? onCopyFile;

  /// For files attached to a test or a homework.
  final void Function(GradeGroupSubmission submission)? onOpenAttachment;
  final void Function(GradeGroupSubmission submission)? onSaveAttachmentAs;
  final void Function(GradeGroupSubmission submission)? onCopyAttachment;
  final bool noInternet;

  /// Whether the student is (or will be) away during this lesson.
  final AbsenceMark absenceMark;

  /// Shown at the bottom, inside the card: the lesson's notes (#29).
  final Widget? footer;

  const CalendarCard({
    super.key,
    required this.hour,
    required this.theme,
    required this.selected,
    required this.onOpenFile,
    required this.noInternet,
    this.lessonTimes = const [],
    this.onSaveFileAs,
    this.onCopyFile,
    this.onOpenAttachment,
    this.onSaveAttachmentAs,
    this.onCopyAttachment,
    this.absenceMark = AbsenceMark.none,
    this.footer,
  });

  String formatTime(UtcDateTime dateTime) {
    return DateFormat.Hm(dateLocale).format(dateTime);
  }

  /// The block's span according to the configured timetable.
  ///
  /// Falls back to what the register sent when a lesson is not in the table at
  /// all — better a time that is slightly off than none.
  String _lessonTimeLabel() {
    final start = LessonTimes.forHour(lessonTimes, hour.fromHour);
    final end = LessonTimes.forHour(lessonTimes, hour.toHour);
    if (start != null && end != null) {
      return "${start.startLabel} – ${end.endLabel}";
    }
    return hour.timeSpans
        .map((span) => "${formatTime(span.from)} – ${formatTime(span.to)}")
        .join(", ");
  }

  @override
  Widget build(BuildContext context) {
    final absence = absenceStyle(context, absenceMark);
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: selected
            ? BorderSide(
                color: Theme.of(context).colorScheme.secondary,
                width: 2,
              )
            : absence != null
                ? BorderSide(color: absence.color, width: 1.5)
                : BorderSide.none,
      ),
      color: absence != null
          ? Color.alphaBlend(
              absence.color.withValues(alpha: 0.08),
              Theme.of(context).scaffoldBackgroundColor,
            )
          : Theme.of(context).scaffoldBackgroundColor,
      elevation: 3,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header (name + teacher)
            Row(
              children: [
                CircledLetter(
                  letter: hour.subject.characters.first,
                  color: Color(theme.color),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    hour.subject,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
              ],
            ),
            if (absence != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    Icon(absence.icon, size: 16, color: absence.color),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        absence.label,
                        style: Theme.of(context)
                            .textTheme
                            .labelMedium
                            ?.copyWith(color: absence.color),
                      ),
                    ),
                  ],
                ),
              ),
            // Time (index and time). The times come from the timetable in the
            // settings, not from `hour.timeSpans` — the register reports times
            // of its own that run a quarter of an hour early, and the calendar
            // must not be the one place that still shows them.
            _ContentItem(
              title: hour.fromHour == hour.toHour
                  ? tr("{0}. Stunde", [hour.fromHour])
                  : tr("{0}. – {1}. Stunde", [hour.fromHour, hour.toHour]),
              content: _lessonTimeLabel(),
              icon: Icons.schedule,
            ),

            // Content
            if (hour.teachers.isNotEmpty)
              _ContentItem(
                title: hour.teachers.length == 1
                    ? tr("Lehrer*in")
                    : tr("Lehrer*innen"),
                content: hour.teachers
                    .map((t) => "${t.firstName} ${t.lastName}")
                    .join(", "),
                icon: hour.teachers.length == 1 ? Icons.person : Icons.people,
              ),
            if (hour.rooms.isNotEmpty)
              _ContentItem(
                title: tr("Räume"),
                content: hour.rooms.join(", "),
                icon: Icons.meeting_room,
              ),
            for (final lessonContent in hour.lessonContents) ...[
              _ContentItem(
                title: lessonContent.typeName,
                content: lessonContent.name,
                icon: Icons.school,
              ),
              for (final submission in lessonContent.submissions)
                if (submission.isFile)
                  _SubmissionWidget(
                    submission: submission,
                    noInternet: noInternet,
                    onOpenFile: onOpenFile,
                    onSaveFileAs: onSaveFileAs,
                    onCopyFile: onCopyFile,
                  )
                else
                  _Indented(
                    TeacherAttachment(
                      type: submission.type,
                      title: submission.title,
                      text: submission.text,
                      link: submission.link,
                    ),
                  ),
            ],
            for (final HomeworkExam homeworkExam in hour.homeworkExams) ...[
              if (homeworkExam.warning)
                _ContentItem(
                  title: homeworkExam.typeName,
                  content: homeworkExam.name,
                  icon: Icons.grade,
                  iconColor: Colors.red,
                )
              else
                _ContentItem(
                  title: homeworkExam.typeName,
                  content: homeworkExam.name,
                  icon: Icons.assignment,
                ),
              for (final submission in homeworkExam.submissions ??
                  BuiltList<GradeGroupSubmission>())
                if (!submission.isFile)
                  _Indented(
                    TeacherAttachment(
                      type: submission.type,
                      title: submission.title,
                      text: submission.text,
                      link: submission.link,
                    ),
                  )
                else if (onOpenAttachment != null)
                  _Indented(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AttachmentActions(
                          name: submission.originalName,
                          enabled: submission.fileAvailable || !noInternet,
                          onOpen: () => onOpenAttachment!(submission),
                          onSaveAs: onSaveAttachmentAs == null
                              ? null
                              : () => onSaveAttachmentAs!(submission),
                          onCopy: onCopyAttachment == null
                              ? null
                              : () => onCopyAttachment!(submission),
                        ),
                        AnimatedLinearProgressIndicator(
                            show: submission.downloading),
                      ],
                    ),
                  ),
            ],
            if (footer != null) footer!,
          ]
              .expand(
                (element) => [
                  const SizedBox(height: 8),
                  element,
                ],
              )
              .toList(),
        ),
      ),
    );
  }
}

/// A letter in a colored circle
class CircledLetter extends StatelessWidget {
  final String letter;
  final Color color;
  const CircledLetter({
    super.key,
    required this.letter,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final textColor =
        ThemeData.estimateBrightnessForColor(color) == Brightness.dark
            ? Colors.white
            : Colors.black;
    return Container(
      width: 45,
      height: 45,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
      ),
      child: Center(
        child: Text(
          letter,
          style: TextStyle(
            color: textColor,
            fontSize: 24,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }
}

class _ContentItem extends StatelessWidget {
  final String title, content;
  final IconData icon;
  final Color iconColor;
  const _ContentItem({
    required this.title,
    required this.content,
    required this.icon,
    this.iconColor = Colors.grey,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Icon(
            icon,
            color: iconColor,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              SelectableText(content),
            ],
          ),
        )
      ],
    );
  }
}

/// Places an attachment under the entry it belongs to.
class _Indented extends StatelessWidget {
  const _Indented(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 32),
      child: child,
    );
  }
}

class _SubmissionWidget extends StatelessWidget {
  final LessonContentSubmission submission;
  final bool noInternet;
  final SubmissionCallback onOpenFile;

  /// Optional so the widget keeps working where only opening is wired up.
  final SubmissionCallback? onSaveFileAs;
  final SubmissionCallback? onCopyFile;

  const _SubmissionWidget({
    required this.submission,
    required this.noInternet,
    required this.onOpenFile,
    this.onSaveFileAs,
    this.onCopyFile,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Icon(
            Icons.attachment,
            color: Colors.grey,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr("Anhang"),
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              AttachmentActions(
                name: submission.originalName,
                enabled: submission.fileAvailable || !noInternet,
                onOpen: () => onOpenFile(submission),
                onSaveAs: onSaveFileAs == null
                    ? null
                    : () => onSaveFileAs!(submission),
                onCopy:
                    onCopyFile == null ? null : () => onCopyFile!(submission),
              ),
              AnimatedLinearProgressIndicator(show: submission.downloading),
            ],
          ),
        ),
      ],
    );
  }
}
