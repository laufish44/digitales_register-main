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

part of 'middleware.dart';

final _settingsMiddleware =
    MiddlewareBuilder<AppState, AppStateBuilder, AppActions>()
      ..add(GradesActionsNames.loaded, _updateSubjectThemes)
      ..add(DashboardActionsNames.loaded, _updateSubjectThemes)
      ..add(CalendarActionsNames.loaded, _updateSubjectThemes)
      ..add(SettingsActionsNames.setAppLanguage, _setAppLanguage)
      ..add(
          SettingsActionsNames.setSyncRegisterLanguage, _syncRegisterLanguage);

/// #35: the language belongs to the device (i18n.dart keeps it); the store
/// only mirrors it.
Future<void> _setAppLanguage(
    MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
    ActionHandler next,
    Action<String> action) async {
  await next(action);
  await rememberLanguage(action.payload);
  if (api.state.settingsState.syncRegisterLanguage) {
    await _updateRegisterLanguage(api);
  }
}

Future<void> _syncRegisterLanguage(
    MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
    ActionHandler next,
    Action<bool> action) async {
  await next(action);
  if (action.payload) await _updateRegisterLanguage(api);
}

/// `api/profile/updateLanguage` (found in the fork by Tobias Bucci): the
/// register then writes its own texts in that language too. Best effort.
Future<void> _updateRegisterLanguage(
    MiddlewareApi<AppState, AppStateBuilder, AppActions> api) async {
  if (api.state.noInternet || !api.state.loginState.loggedIn) return;
  try {
    final dynamic result = await wrapper.send(
      "api/profile/updateLanguage",
      // The language just chosen: the app switches to it only on its next
      // frame, so currentLanguage may still be the old one here.
      args: {"language": resolveLanguage(languageSetting.value)},
    );
    if (result == null || (result is Map && result["error"] != null)) {
      showSnackBar(tr("Die Sprache im Register konnte nicht geändert werden."));
      return;
    }
    // What the register wrote before is in the old language.
    await api.actions.dashboardActions.load(api.state.dashboardState.future);
    await api.actions.notificationsActions.load();
  } catch (e) {
    log("updateLanguage failed", error: e);
  }
}

Future<void> _updateSubjectThemes(
    MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
    ActionHandler next,
    Action action) async {
  await next(action);
  final allSubjects = api.state.extractAllSubjects();
  await api.actions.settingsActions.updateSubjectThemes(allSubjects);
  // Piggybacks on the existing handler for dashboard/calendar/grades "loaded"
  // rather than registering a second one: built_redux chains handlers for the
  // same action, so a second one would dispatch through to the reducer twice.
  unawaited(prefetchAttachments(api));
}
