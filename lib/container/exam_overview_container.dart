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

import 'package:dr/actions/app_actions.dart';
import 'package:dr/app_state.dart';
import 'package:dr/container/sidebar_container.dart' show openCalendarOn;
import 'package:dr/main.dart' show actions;
import 'package:dr/stats.dart';
import 'package:dr/ui/exam_overview_page.dart';
import 'package:dr/utc_date_time.dart';
import 'package:dr/util.dart';
import 'package:flutter/material.dart';
import 'package:flutter_built_redux/flutter_built_redux.dart';

class ExamOverviewContainer extends StatelessWidget {
  const ExamOverviewContainer({super.key});

  @override
  Widget build(BuildContext context) {
    return StoreConnection<AppState, AppActions, _ExamOverviewVM>(
      connect: (state) => _ExamOverviewVM(state.calendarState,
          state.dashboardState, state.settingsState.subjectThemes.toMap()),
      builder: (context, vm, _) {
        final exams = ExamCountdown.upcoming(
          vm.calendar,
          now: now,
          dashboard: vm.dashboard,
          within: const Duration(days: 180),
          includeCalendar: true,
          includeReminders: false,
          // `warning` is the register's "this is a test" (homework == 0);
          // `isExam` alone also covers homework a teacher entered.
        ).where((e) => e.warning).toList();
        return ExamOverviewPage(
          exams: exams,
          now: now,
          busyWeeks: ExamDensity.perWeek(
            calendar: vm.calendar,
            dashboard: vm.dashboard,
            now: now,
          ),
          subjectColors: {
            for (final entry in vm.themes.entries)
              entry.key: Color(entry.value.color),
          },
          onOpenDay: (UtcDateTime day) => openCalendarOn(actions, day),
        );
      },
    );
  }
}

class _ExamOverviewVM {
  _ExamOverviewVM(this.calendar, this.dashboard, this.themes);

  final CalendarState calendar;
  final DashboardState dashboard;
  final Map<String, SubjectTheme> themes;

  @override
  bool operator ==(Object other) =>
      other is _ExamOverviewVM &&
      identical(other.calendar, calendar) &&
      identical(other.dashboard, dashboard);

  @override
  int get hashCode => Object.hash(calendar, dashboard);
}
