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
import 'package:built_value/built_value.dart';
import 'package:dr/actions/app_actions.dart';
import 'package:dr/actions/login_actions.dart';
import 'package:dr/app_state.dart';
import 'package:dr/middleware/middleware.dart';
import 'package:dr/school_year.dart';
import 'package:dr/ui/sidebar.dart';
import 'package:dr/utc_date_time.dart';
import 'package:dr/util.dart';
import 'package:flutter/material.dart' hide Builder;
import 'package:flutter_built_redux/flutter_built_redux.dart';

part 'sidebar_container.g.dart';

class SidebarContainer extends StatelessWidget {
  final bool tabletMode;
  final VoidCallback goHome;
  final Pages currentSelected;

  const SidebarContainer(
      {super.key,
      required this.tabletMode,
      required this.goHome,
      required this.currentSelected});
  @override
  Widget build(BuildContext context) {
    return StoreConnection<AppState, AppActions, SidebarViewModel>(
      builder: (BuildContext context, state, AppActions actions) {
        return Sidebar(
          currentSelected: currentSelected,
          drawerExpanded: state.drawerInitiallyFullyExpanded,
          goHome: goHome,
          onDrawerExpansionChange:
              actions.settingsActions.drawerExpandedChange.call,
          tabletMode: tabletMode,
          userIcon: state.userIcon,
          username: state.username,
          showAbsences: actions.routingActions.showAbsences.call,
          showCalendar: actions.routingActions.showCalendar.call,
          showCertificate: actions.routingActions.showCertificate.call,
          showGrades: actions.routingActions.showGrades.call,
          showMessages: actions.routingActions.showMessages.call,
          showStatistics: actions.routingActions.showStatistics.call,
          showMore: actions.routingActions.showMore.call,
          showSettings: actions.routingActions.showSettings.call,
          otherAccounts: state.otherAccounts.toList(),
          selectAccount: actions.loginActions.selectAccount.call,
          addAccount: actions.loginActions.addAccount.call,
          logout: () => actions.loginActions.logout(
            LogoutPayload(
              (b) => b
                ..hard = true
                ..forced = false,
            ),
          ),
          passwordSavingEnabled: state.passwordSavingEnabled,
          holidayCountdown: state.holidayCountdown,
          lastDayCountdown: state.lastDayCountdown,
          // Tapping a countdown opens the calendar at the week it points to,
          // which is the thing one actually wants to look at.
          showCountdownDate: (date) => openCalendarOn(actions, date),
        );
      },
      connect: (AppState state) {
        final settings = state.settingsState;
        return SidebarViewModel(
          (b) => b
            ..username = state.config?.fullName ?? state.loginState.username
            ..userIcon = state.config?.imgSource
            ..drawerInitiallyFullyExpanded = settings.drawerFullyExpanded
            ..otherAccounts = state.loginState.otherAccounts.toBuilder()
            ..passwordSavingEnabled = !settings.noPasswordSaving
            ..showCountdown = settings.showSchoolYearCountdown
            ..holidays = settings.holidays.toBuilder()
            ..lastSchoolDay = settings.lastSchoolDay,
        );
      },
    );
  }
}

/// Opens the calendar at [date] and selects that day.
///
/// Holidays often begin on a Saturday, and the calendar only lays out school
/// days — so the first weekday of the break is what actually has a page. Just
/// setting the week would leave the user to find the day themselves.
///
/// One step after the other: opening the calendar jumps to this week and
/// clears the selection when it is done, which used to land after the jump
/// and undo it.
Future<void> openCalendarOn(AppActions actions, UtcDateTime date) async {
  final day = firstWeekdayFrom(date);
  final monday = toMonday(day);
  await actions.routingActions.showCalendar();
  await actions.calendarActions.setCurrentMonday(monday);
  await actions.calendarActions.select(
    CalendarSelection((b) => b..date = day),
  );
  await actions.calendarActions.load(monday);
}

/// [date] itself, or the next Monday when it falls on a weekend.
UtcDateTime firstWeekdayFrom(UtcDateTime date) {
  var day = UtcDateTime(date.year, date.month, date.day);
  while (day.weekday == DateTime.saturday || day.weekday == DateTime.sunday) {
    day = day.add(const Duration(days: 1));
  }
  return day;
}

abstract class SidebarViewModel
    implements Built<SidebarViewModel, SidebarViewModelBuilder> {
  String? get username;

  String? get userIcon;
  bool get drawerInitiallyFullyExpanded;
  bool get passwordSavingEnabled;
  BuiltList<String> get otherAccounts;

  /// The raw settings rather than the countdowns themselves: [Countdown] is a
  /// plain class, and built_value compares its fields to decide whether the
  /// sidebar has to be rebuilt.
  bool get showCountdown;
  BuiltList<HolidayPeriod> get holidays;
  UtcDateTime? get lastSchoolDay;

  Countdown? get holidayCountdown =>
      showCountdown ? SchoolYear.nextHolidays(holidays, now: now) : null;

  Countdown? get lastDayCountdown =>
      showCountdown ? SchoolYear.lastDay(lastSchoolDay, now: now) : null;

  factory SidebarViewModel([void Function(SidebarViewModelBuilder)? updates]) =
      _$SidebarViewModel;
  SidebarViewModel._();
}
