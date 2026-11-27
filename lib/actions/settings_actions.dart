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

import 'package:built_collection/built_collection.dart';
import 'package:built_redux/built_redux.dart';

import 'package:dr/app_state.dart';
import 'package:dr/utc_date_time.dart';

part 'settings_actions.g.dart';

abstract class SettingsActions extends ReduxActions {
  factory SettingsActions() => _$SettingsActions();
  SettingsActions._();

  abstract final ActionDispatcher<bool> saveNoPass;
  abstract final ActionDispatcher<bool> saveNoData;
  abstract final ActionDispatcher<bool> deleteDataOnLogout;
  abstract final ActionDispatcher<BuiltMap<String, String>> subjectNicks;
  abstract final ActionDispatcher<BuiltList<String>> ignoreSubjectsForAverage;
  abstract final ActionDispatcher<MapEntry<String, SubjectTheme>>
      setSubjectTheme;
  abstract final ActionDispatcher<List<String>> updateSubjectThemes;
  abstract final ActionDispatcher<bool> askWhenDeleteReminder;
  abstract final ActionDispatcher<bool> gradesTypeSorted;
  abstract final ActionDispatcher<bool> showCancelledGrades;
  abstract final ActionDispatcher<bool> showGradesDiagram;
  abstract final ActionDispatcher<bool> showAllSubjectsAverage;
  abstract final ActionDispatcher<bool> markNotSeenDashboardEntries;
  abstract final ActionDispatcher<bool> deduplicateDashboardEntries;
  abstract final ActionDispatcher<bool> showCalendarSubjectNicksBar;
  abstract final ActionDispatcher<bool> drawerExpandedChange;
  abstract final ActionDispatcher<bool> dashboardColorBorders;
  abstract final ActionDispatcher<bool> calendarColorBackground;
  abstract final ActionDispatcher<bool> dashboardColorTestsInRed;
  abstract final ActionDispatcher<bool> setNotificationsEnabled;
  abstract final ActionDispatcher<int> setNotificationInterval;
  abstract final ActionDispatcher<bool> setBackgroundServiceEnabled;
  abstract final ActionDispatcher<bool> setShowGradeTrends;
  abstract final ActionDispatcher<bool> setAbsenceWarningEnabled;
  abstract final ActionDispatcher<int> setAbsenceWarningThreshold;
  abstract final ActionDispatcher<bool> setPrefetchAttachments;
  abstract final ActionDispatcher<bool> setAbsenceEntryEnabled;
  abstract final ActionDispatcher<bool> setMessageComposeEnabled;
  abstract final ActionDispatcher<bool> setMarkAbsencesInCalendar;
  abstract final ActionDispatcher<String> setThemePreset;
  abstract final ActionDispatcher<bool> setUpdateCheckEnabled;
  abstract final ActionDispatcher<String> setReleaseSource;

  /// The whole list at once, which is also how reordering is expressed.
  abstract final ActionDispatcher<BuiltList<DashboardWidgetConfig>>
      setDashboardWidgets;

  /// Subject to target grade, scaled by 100. A value of 0 removes the target.
  abstract final ActionDispatcher<MapEntry<String, int>> setGradeTarget;

  abstract final ActionDispatcher<BuiltList<HolidayPeriod>> setHolidays;
  abstract final ActionDispatcher<UtcDateTime?> setLastSchoolDay;
  abstract final ActionDispatcher<bool> setShowSchoolYearCountdown;
  abstract final ActionDispatcher<int> setWeeklyLessons;
  abstract final ActionDispatcher<bool> setShowAbsenceBudget;

  /// The whole timetable at once; it is renumbered and sorted on the way in.
  abstract final ActionDispatcher<BuiltList<LessonTime>> setLessonSchedule;

  abstract final ActionDispatcher<bool> setPrefetchWholeCalendar;

  /// 1 or 2.
  abstract final ActionDispatcher<int> setSemestersPerYear;
  abstract final ActionDispatcher<String> setStartPage;
  abstract final ActionDispatcher<bool> setShowSchoolEndCountdown;
  abstract final ActionDispatcher<bool> setDashboardCompactView;
  abstract final ActionDispatcher<bool> setEveningSummaryEnabled;

  /// Minutes after midnight.
  abstract final ActionDispatcher<int> setEveningSummaryMinutes;

  /// The whole list of lesson notes, encoded (lesson_notes.dart).
  abstract final ActionDispatcher<BuiltList<String>> setLessonNotes;
  abstract final ActionDispatcher<String> setAppLanguage;
  abstract final ActionDispatcher<bool> setSyncRegisterLanguage;

  /// Switches one optional feature (extras.dart) on or off.
  abstract final ActionDispatcher<MapEntry<String, bool>> setExtraEnabled;
  abstract final ActionDispatcher<int> setExamReminderMinutes;
  abstract final ActionDispatcher<int> setMensaReminderMinutes;
  abstract final ActionDispatcher<BuiltList<int>> setMensaReminderWeekdays;
  abstract final ActionDispatcher<bool> setAppLockEnabled;
}
