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

import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:io';

import 'package:built_redux/built_redux.dart';
import 'package:dio/dio.dart' as dio;
import 'package:dr/absence_request.dart';
import 'package:dr/actions/absences_actions.dart';
import 'package:dr/actions/app_actions.dart';
import 'package:dr/actions/calendar_actions.dart';
import 'package:dr/actions/certificate_actions.dart';
import 'package:dr/actions/dashboard_actions.dart';
import 'package:dr/actions/grades_actions.dart';
import 'package:dr/actions/login_actions.dart';
import 'package:dr/actions/messages_actions.dart';
import 'package:dr/actions/notifications_actions.dart';
import 'package:dr/actions/profile_actions.dart';
import 'package:dr/actions/routing_actions.dart';
import 'package:dr/actions/save_pass_actions.dart';
import 'package:dr/actions/settings_actions.dart';
import 'package:dr/app_state.dart';
import 'package:dr/container/absences_page_container.dart';
import 'package:dr/container/calendar_container.dart';
import 'package:dr/container/certificate_container.dart';
import 'package:dr/container/grades_page_container.dart';
import 'package:dr/container/messages_container.dart';
import 'package:dr/container/more_page_container.dart';
import 'package:dr/container/settings_page.dart';
import 'package:dr/container/statistics_container.dart';
import 'package:dr/course_materials.dart';
import 'package:dr/data.dart';
import 'package:dr/desktop.dart';
import 'package:dr/diagnostics.dart';
import 'package:dr/file_actions.dart';
import 'package:dr/file_opener.dart';
import 'package:dr/home_widgets.dart';
import 'package:dr/background/android_background.dart';
import 'package:dr/background/windows_autostart.dart';
import 'package:dr/main.dart';
import 'package:dr/extras.dart';
import 'package:dr/i18n.dart';
import 'package:dr/planned_absences_runner.dart'
    show checkPlannedAbsencesNow, plannedAbsencesAfterLogin;
import 'package:dr/notifications/daily_reminders.dart';
import 'package:dr/notifications/notification_service.dart';
import 'package:dr/notifications/notification_store.dart';
import 'package:dr/notifications/notification_watcher.dart';
import 'package:dr/notifications/summaries.dart';
import 'package:dr/remote_config.dart';
import 'package:dr/school_year.dart';
import 'package:dr/serializers.dart';
import 'package:dr/settings_sync.dart';
import 'package:dr/ui/app_banners.dart';
import 'package:dr/ui/dialog.dart';
import 'package:dr/update/update_service.dart';
import 'package:dr/utc_date_time.dart';
import 'package:dr/util.dart';
import 'package:dr/wrapper.dart';
import 'package:flutter/material.dart' hide Action, Notification;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:intl/intl.dart';
import 'package:mocktail/mocktail.dart';
import 'package:mutex/mutex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

part 'absences.dart';
part 'calendar.dart';
part 'certificate.dart';
part 'course_materials.dart';
part 'dashboard.dart';
part 'grades.dart';
part 'login.dart';
part 'messages.dart';
part 'notifications.dart';
part 'pass.dart';
part 'profile.dart';
part 'routing.dart';
part 'settings.dart';

late FlutterSecureStorage secureStorage;

@visibleForTesting
Wrapper wrapper = Wrapper();

List<Middleware<AppState, AppStateBuilder, AppActions>> middleware({
  @visibleForTesting bool includeErrorMiddleware = true,
}) =>
    [
      if (includeErrorMiddleware) _errorMiddleware,
      if (diagnosticsEnabled) _diagnosticsMiddleware,
      _saveStateMiddleware,
      homeWidgetsMiddleware,
      settingsSyncMiddleware,
      (MiddlewareBuilder<AppState, AppStateBuilder, AppActions>()
            ..add(LoginActionsNames.updateLogout, _tap)
            ..add(SettingsActionsNames.saveNoData, _saveNoData)
            ..add(AppActionsNames.deleteData, _deleteData)
            ..add(AppActionsNames.load, _load)
            ..add(AppActionsNames.start, _start)
            ..add(DashboardActionsNames.refresh, _refresh)
            ..add(AppActionsNames.refreshNoInternet, _refreshNoInternet)
            ..add(AppActionsNames.noInternet, _noInternet)
            ..add(LoginActionsNames.loggedIn, _loggedIn)
            ..add(AppActionsNames.restarted, _restarted)
            ..combine(_absencesMiddleware)
            ..combine(_calendarMiddleware)
            ..combine(_dashboardMiddleware)
            ..combine(_gradesMiddleware)
            ..combine(_loginMiddleware)
            ..combine(_notificationsMiddleware)
            ..combine(_passMiddleware)
            ..combine(routingMiddleware)
            ..combine(_certificateMiddleware)
            ..combine(_messagesMiddleware)
            ..combine(_profileMiddleware)
            ..combine(_settingsMiddleware))
          .build(),
    ];

/// Diagnose builds: every action, to line the log up with what happened.
NextActionHandler _diagnosticsMiddleware(
        MiddlewareApi<AppState, AppStateBuilder, AppActions> api) =>
    (ActionHandler next) => (Action action) async {
          Diagnostics.log("aktion", action.name);
          await next(action);
        };

NextActionHandler _errorMiddleware(
        MiddlewareApi<AppState, AppStateBuilder, AppActions> api) =>
    (ActionHandler next) => (Action action) async {
          Future<void> handleError(dynamic e, StackTrace? trace) async {
            log("Error caught by error middleware",
                error: e, stackTrace: trace);
            var stackTrace = trace;
            try {
              stackTrace ??= e.stackTrace as StackTrace?;
            } catch (e) {
              // we can't get a stack trace
            }
            var error = e.toString();
            if (e is! ParseException) {
              // ParseExceptions will already provide a more precise stack trace
              error += "\n\n$stackTrace";
            }
            error += tr("\n\nApp Version: {0}\nOS: {1}\nServer: {2}",
                [appVersion, Platform.operatingSystem, api.state.url]);
            await navigatorKey?.currentState?.push(
              MaterialPageRoute<void>(
                fullscreenDialog: true,
                builder: (_) {
                  return Scaffold(
                    appBar: AppBar(
                      backgroundColor: Colors.red,
                      title: Text(tr("Fehler!")),
                    ),
                    body: ListView(
                      padding: const EdgeInsets.all(16),
                      children: <Widget>[
                        Center(
                          child: ElevatedButton(
                            onPressed: () async {
                              await launchUrl(
                                Uri.parse(
                                  "https://docs.google.com/forms/d/e/1FAIpQLScTmSAZzj0bjwX_8IHVx9dVTTVrncJJpZo_D20dF7mrnU_zdQ/viewform?usp=sf_link&entry.1875208362=${Uri.encodeQueryComponent(error)}",
                                ),
                              );
                            },
                            child: Text(tr("Entwickler benachrichtigen")),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(8.0),
                          child: Text(
                            tr("""
Ein Fehler ist aufgetreten.
{0}

 --  Fehlerprotokoll: --

{1}""", [
                              e is UnexpectedLogoutException
                                  ? tr("""

Dieser Fehler kann auftreten, wenn zwei Geräte gleichzeitig auf dasselbe Konto zugreifen.
In diesem Fall kannst du versuchen, die App zu schließen und erneut zu öffnen.

Falls dies nicht zutrifft, bitte benachrichtige uns, damit wir diesen Fehler beheben können.""")
                                  : e is ParseException
                                      ? tr("""

Beim Einlesen der Daten ist ein Fehler aufgetreten.
Bitte benachrichtige uns, damit wir diesen Fehler beheben können.
Bitte beachte, dass das Fehlerprotokoll möglicherweise private Daten enthält.""")
                                      : tr("""

Eine Funktion wird eventuell noch nicht unterstützt.
Bitte benachrichtige uns, damit wir diesen Fehler beheben können:"""),
                              error
                            ]),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            );
          }

          if (action.name == AppActionsNames.error.name) {
            await handleError(action.payload, null);
          } else {
            try {
              await next(action);
            } catch (e, stackTrace) {
              await handleError(e, stackTrace);
            }
          }
        };

void _tap(MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
    ActionHandler next, Action<void> action) {
  wrapper.interaction();
  // do not call next: this action is only to update the logout time
}

Future<void> _refreshNoInternet(
    MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
    ActionHandler next,
    Action<void> action) async {
  await next(action);
  final noInternet = await wrapper.refreshNoInternet();
  await api.actions.noInternet(noInternet);
}

Future<void> _noInternet(
    MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
    ActionHandler next,
    Action<bool> action) async {
  final prevNoInternet = api.state.noInternet;
  await next(action);
  final noInternet = api.state.noInternet;
  if (prevNoInternet != noInternet) {
    Diagnostics.logWithStack(
        "verbindung", "App jetzt ${noInternet ? "OFFLINE" : "online"}");
    if (noInternet) {
      showSnackBar(tr("Keine Verbindung"));

      wrapper.logout(
        hard: false,
        logoutForcedByServer: true,
      );
      _watchForConnection(api);
    } else {
      _reconnect?.cancel();
      _reconnect = null;
      await api.actions.dashboardActions.refresh();
    }
  }
}

/// While marked offline, looks for the connection again on its own — before,
/// it took the button or a restart, even long after the network was back.
/// Every 15 seconds at first, then every minute.
Timer? _reconnect;

void _watchForConnection(
    MiddlewareApi<AppState, AppStateBuilder, AppActions> api) {
  _reconnect?.cancel();
  var tries = 0;
  var checking = false;
  _reconnect = Timer.periodic(const Duration(seconds: 15), (timer) async {
    if (!api.state.noInternet) {
      timer.cancel();
      return;
    }
    tries++;
    // After two minutes only every fourth tick, i.e. once a minute.
    if (tries > 8 && tries % 4 != 0) return;
    if (checking) return;
    checking = true;
    try {
      await api.actions.refreshNoInternet();
    } finally {
      checking = false;
    }
  });
}

Future<void> _load(MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
    ActionHandler next, Action<void> action) async {
  // By resetting the wrapper we clear all cookies.
  // However we don't want to reset the wrapper in tests
  if (wrapper is! Mock) {
    wrapper = Wrapper();
  }
  wrapper.noInternet = api.state.noInternet;
  await next(action);
  if (!api.state.noInternet) _popAll();
  dynamic login;
  try {
    login = json.decode(await secureStorage.read(key: "login") ?? "{}");
  } catch (e) {
    login = const <Never, Never>{};
    showSnackBar(tr("Fehler beim Laden der gespeicherten Daten"));
    log("Failed to load login credentials", error: e);
    try {
      await secureStorage.deleteAll();
    } catch (e) {
      showSnackBar(tr("Bitte versuche, die App neu zu installieren."));
    }
  }

  final user = getString(login["user"]);
  final pass = getString(login["pass"]);
  final url = getString(login["url"]);
  final List<String> otherAccounts = List.from(
    (login["otherAccounts"] as List?)
            ?.map<String>((dynamic login) => login["user"] as String) ??
        <String>[],
  );
  await api.actions.loginActions.setAvailableAccounts(otherAccounts);
  if ((api.state.url != null && api.state.url != url) ||
      (api.state.loginState.username != null &&
          api.state.loginState.username != user)) {
    // TODO: Figure out when exactly we'd hit this code path and how to handle it better.
    await api.actions.savePassActions.delete();
    await api.actions.routingActions.showLogin();
  } else {
    if (user != null && pass != null) {
      await api.actions.loginActions.login(
        LoginPayload((b) => b
          ..user = user
          ..pass = pass
          ..url = url
          ..fromStorage = true),
      );
    } else {
      await api.actions.routingActions.showLogin();
    }
  }
}

Future<void> _refresh(MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
    ActionHandler next, Action<void> action) async {
  await next(action);
  await Future.wait([
    api.actions.dashboardActions.load(api.state.dashboardState.future),
    api.actions.notificationsActions.load(),
  ]);
}

Future<void> _loggedIn(MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
    ActionHandler next, Action<LoggedInPayload> action) async {
  if (action.payload.fromStorage) {
    // If we logged in with saved credentials password saving must be enabled.
    wrapper.safeMode = false;
  }
  if (!api.state.settingsState.noPasswordSaving &&
      !action.payload.fromStorage) {
    await api.actions.savePassActions.save();
  }
  deletedData = false;
  // Planned absences belong to the account (#42): on a switch, the ones of
  // the account before are put aside before anything can send them.
  await plannedAbsencesAfterLogin(
      "${action.payload.username}@${wrapper.loginAddress}");
  final key = getStorageKey(action.payload.username, wrapper.loginAddress);
  if (!api.state.loginState.loggedIn && !action.payload.secondaryOnlineLogin) {
    log("loading state");
    final state = await _readFromStorage(key);
    if (state != null) {
      try {
        final serializedState =
            serializers.deserialize(json.decode(state) as Object);
        if (serializedState is SettingsState) {
          await api.actions.mountAppState(
            api.state.rebuild(
              (b) => b
                ..settingsState.replace(
                  // Override the previous password saving setting with whatever the user chose this time.
                  serializedState.rebuild(
                    (b) => b.noPasswordSaving =
                        api.state.settingsState.noPasswordSaving,
                  ),
                ),
            ),
          );
        } else if (serializedState is AppState) {
          final currentState = api.state;
          await api.actions.mountAppState(
            serializedState.rebuild(
              (b) => b
                ..loginState.replace(currentState.loginState)
                ..noInternet = currentState.noInternet
                ..config = currentState.config?.toBuilder()
                ..dashboardState.future = true
                ..gradesState.semester.replace(
                      currentState.gradesState.semester == Semester.all
                          ? serializedState.gradesState.semester
                          : currentState.gradesState.semester,
                    )
                // Override the previous password saving setting with whatever the user chose this time.
                ..settingsState.noPasswordSaving =
                    api.state.settingsState.noPasswordSaving,
            ),
          );
        }

        // next not at the beginning: bug fix (serialization)
        await next(action);

        await api.actions.settingsActions
            .saveNoPass(api.state.settingsState.noPasswordSaving);
      } catch (e) {
        showSnackBar(tr("Fehler beim Laden der gespeicherten Daten"));
        log("Failed to load data", error: e);
        await next(action);
      }
    } else {
      await next(action);
    }

    _popAll();
  } else {
    await next(action);
  }
  // The start page from the settings (#22) — unless a link opened the app
  // on a page of its own (those come as callbacks).
  final redirected = api.state.loginState.callAfterLogin.isNotEmpty;
  for (final callback in api.state.loginState.callAfterLogin) {
    callback();
  }
  if (!redirected) await _openStartPage(api);
  if (!action.payload.offlineOnly) {
    await api.actions.dashboardActions.load(api.state.dashboardState.future);
    await api.actions.notificationsActions.load();
  }
  await startWatchingForNotifications(api);
  unawaited(_checkForUpdate(api));
  unawaited(_refreshRemoteConfig());
  // The same settings on every device, kept in the register (settings_sync).
  if (!action.payload.offlineOnly) {
    unawaited(SettingsSync.instance.syncAfterLogin(api, wrapper));
  }
  // The new account's plans from the register right away (#42).
  if (!action.payload.offlineOnly) unawaited(checkPlannedAbsencesNow());
  // Not awaited: it takes a minute or so and nothing on screen waits for it.
  if (!action.payload.offlineOnly) unawaited(prefetchWholeCalendar(api));
}

/// Once per start of the app: a second login (offline first, then online)
/// must not pull the user back from a page they opened meanwhile.
var _startPageOpened = false;

Future<void> _openStartPage(
    MiddlewareApi<AppState, AppStateBuilder, AppActions> api) async {
  if (_startPageOpened) return;
  _startPageOpened = true;
  final routing = api.actions.routingActions;
  switch (api.state.settingsState.startPage) {
    case "grades":
      await routing.showGrades();
    case "absences":
      await routing.showAbsences();
    case "calendar":
      await routing.showCalendar();
    case "certificate":
      await routing.showCertificate();
    case "messages":
      await routing.showMessages();
    case "statistics":
      await routing.showStatistics();
  }
}

/// Looks for a newer release once per session and offers it.
///
/// Silent when nothing is configured, nothing is newer, or the server cannot
/// be reached — an update check must never get in the way of using the app.
var _updateChecked = false;

Future<void> _checkForUpdate(
    MiddlewareApi<AppState, AppStateBuilder, AppActions> api) async {
  if (_updateChecked) return;
  final settings = api.state.settingsState;
  if (!settings.updateCheckEnabled || settings.releaseSource.isEmpty) return;
  _updateChecked = true;

  final result =
      await const UpdateService().check(baseUrl: settings.releaseSource);
  // A failure is only logged here; the check on startup must not interrupt.
  // The button in the settings does say what went wrong.
  if (result.failedToCheck) {
    log("update check on startup: ${result.error}");
    return;
  }
  if (!result.hasUpdate) return;
  // A banner, not a dialog: the app stays usable, and "Später" is one tap.
  showUpdateBanner(result.update!);
}

/// Fetches `remote/config.json` (school calendar, notices) once per session.
/// The calendar is used from the next start on; notices show right away.
var _remoteConfigFetched = false;

Future<void> _refreshRemoteConfig() async {
  if (_remoteConfigFetched) return;
  _remoteConfigFetched = true;
  final config = await RemoteConfig.refresh();
  if (config == null) return;
  final notices = await RemoteConfig.unseenNotices(
    config,
    platform: Platform.operatingSystem,
    today: now,
  );
  if (notices.isNotEmpty) showRemoteNotices(notices);
}

var _saveUnderway = false;

var _lastSave = "";
String? _lastUsernameSaved;
late AppState _stateToSave;
// This is to avoid saving data in an action right after deleting data,
// which would restore it.
@visibleForTesting
bool deletedData = false;

NextActionHandler _saveStateMiddleware(
        MiddlewareApi<AppState, AppStateBuilder, AppActions> api) =>
    (ActionHandler next) => (Action action) async {
          await next(action);
          if (api.state.loginState.loggedIn &&
              api.state.loginState.username != null) {
            _stateToSave = api.state;
            final bool immediately =
                action.name == AppActionsNames.saveState.name;
            if (_saveUnderway && !immediately) {
              return;
            }

            _saveUnderway = true;

            Future<void> save() async {
              final state = _stateToSave;
              final user = getStorageKey(
                state.loginState.username,
                wrapper.loginAddress,
              );
              _saveUnderway = false;
              String toSave;
              if (!state.settingsState.noDataSaving && !deletedData) {
                toSave = json.encode(
                  serializers.serialize(state),
                );
              } else {
                toSave = json.encode(
                  serializers.serialize(state.settingsState),
                );
              }
              if (_lastSave == toSave && _lastUsernameSaved == user) return;
              _lastSave = toSave;
              _lastUsernameSaved = user;
              await _writeToStorage(
                user,
                toSave,
              );
            }

            if (immediately) {
              await save();
            } else {
              Future.delayed(const Duration(seconds: 5), save);
            }
          }
        };

String getStorageKey(String? user, String server) {
  // This is safe because the default Map in dart is a LinkedHashMap, which mantains
  // a stable ordering of its items.
  return json.encode({"username": user, "server_url": server});
}

String escapeKey(String key) {
  if (Platform.isWindows) {
    // secure_storage does not support certain characters on Windows.
    return key.replaceAll(RegExp(r'[\\/:*?"<>|]'), "_");
  }
  return key;
}

Future<void> _writeToStorage(String key, String txt) async {
  await secureStorage.write(key: escapeKey(key), value: txt);
}

Future<String?> _readFromStorage(String key) async {
  try {
    return secureStorage.read(key: escapeKey(key));
  } catch (e) {
    try {
      await secureStorage.deleteAll();
    } catch (e) {
      showSnackBar(tr("Fehler: Bitte versuche, die App neu zu installieren."));
    }
    return null;
  }
}

Future<void> _saveNoData(
  MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
  ActionHandler next,
  Action<void> action,
) async {
  await next(action);
  await api.actions.saveState();
}

Future<void> _deleteData(
  MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
  ActionHandler next,
  Action<void> action,
) async {
  await next(action);
  deletedData = true;
  await api.actions.saveState();
}

Future<void> _restarted(
  MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
  ActionHandler next,
  Action<void> action,
) async {
  await next(action);
  // Dispatched by LifecycleObserver after the app was out of view for a
  // while (#9).
  if (!api.state.loginState.loggedIn) return;
  wrapper.interaction();
  if (api.state.noInternet) {
    // The connection dropped while away (standby, Android's battery saving).
    // Offline every load is skipped, so the app stayed on the old data until
    // refreshed by hand. Coming back online refreshes the dashboard by itself.
    await api.actions.refreshNoInternet();
    if (api.state.noInternet) return;
  }
  _popAll();
  await _refreshCurrentPage(api);
}

/// Reloads what is on screen, not only the dashboard: whoever left the app on
/// the calendar or the grades comes back to that page.
Future<void> _refreshCurrentPage(
    MiddlewareApi<AppState, AppStateBuilder, AppActions> api) async {
  final page = scaffoldKey?.currentState?.currentSelected;
  final refreshes = <Future<void>>[
    // Always: it is the start page and carries the notification count.
    api.actions.dashboardActions.refresh(),
  ];
  switch (page) {
    case Pages.grades:
      refreshes
          .add(api.actions.gradesActions.load(api.state.gradesState.semester));
    case Pages.absences:
      refreshes.add(api.actions.absencesActions.load());
    case Pages.calendar:
      final monday = api.state.calendarState.currentMonday;
      if (monday != null) {
        refreshes.add(api.actions.calendarActions.load(monday));
      }
    case Pages.messages:
      refreshes.add(api.actions.messagesActions.load());
    case Pages.certificate:
      refreshes.add(api.actions.certificateActions.load());
    case Pages.statistics:
      refreshes
        ..add(api.actions.gradesActions.load(api.state.gradesState.semester))
        ..add(api.actions.absencesActions.load());
    default:
  }
  await Future.wait(refreshes);
}

Future<void> _start(
  MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
  ActionHandler next,
  Action<Uri?> action,
) async {
  await api.actions.loginActions.clearAfterLoginCallbacks();
  if (action.payload != null) {
    await api.actions.setUrl(action.payload!.origin);
    final parameters = action.payload!.queryParameters;
    switch (parameters["semesterWechsel"]) {
      case "1":
        await api.actions.loginActions.addAfterLoginCallback(
          () => api.actions.gradesActions.setSemester(Semester.first),
        );
      case "2":
        await api.actions.loginActions.addAfterLoginCallback(
          () => api.actions.gradesActions.setSemester(Semester.second),
        );
    }
    switch (action.payload!.path) {
      case "":
      case "/":
      case "/v2/":
        break;
      case "/v2/login":
        if (parameters["resetmail"] == "true") {
          final email = parameters["email"];
          final token = parameters["token"];
          await api.actions.routingActions.showPassReset(
            ShowPassResetPayload(
              (b) => b
                ..token = token
                ..email = email,
            ),
          );
          return;
        }
        if (parameters["username"] != null) {
          await api.actions.loginActions.setUsername(parameters["username"]!);
        }
        if (parameters["redirect"] != null) {
          await redirectAfterLogin(
              parameters["redirect"]!.replaceFirst("#", ""), api);
        }
      default:
        showSnackBar(tr("Dieser Link konnte nicht geöffnet werden"));
    }
    await redirectAfterLogin(action.payload!.fragment, api);
  }
  await api.actions.load();
}

Future<void> redirectAfterLogin(String location,
    MiddlewareApi<AppState, AppStateBuilder, AppActions> api) async {
  switch (location) {
    case "":
    case "dashboard/student":
      break;
    case "student/absences":
      await api.actions.loginActions.addAfterLoginCallback(
        api.actions.routingActions.showAbsences.call,
      );
    case "calendar/student":
      await api.actions.loginActions.addAfterLoginCallback(
        api.actions.routingActions.showCalendar.call,
      );
    case "student/subjects":
      await api.actions.loginActions.addAfterLoginCallback(
        api.actions.routingActions.showGrades.call,
      );
    case "student/certificate":
      await api.actions.loginActions.addAfterLoginCallback(
        api.actions.routingActions.showCertificate.call,
      );
    case "message/list":
      await api.actions.loginActions.addAfterLoginCallback(
        api.actions.routingActions.showMessages.call,
      );
    default:
      showSnackBar(tr("Dieser Link konnte nicht geöffnet werden"));
  }
}

bool _popAll() {
  var poppedAnything = false;
  navigatorKey?.currentState?.popUntil((route) {
    if (!route.isFirst) {
      poppedAnything = true;
    }
    return route.isFirst;
  });
  nestedNavKey.currentState?.popUntil((route) {
    if (!route.isFirst) {
      poppedAnything = true;
    }
    return route.isFirst;
  });
  return poppedAnything;
}

Future<String> _getAttachmentDownloadDirectory() async {
  if (isDesktop()) {
    // getExternalStorageDirectories is Android only and throws everywhere else,
    // so on desktop we ask for the real "Downloads" folder instead. This also
    // matches what the dialog in [askShouldOverwriteFile] tells the user.
    try {
      final downloads = await getDownloadsDirectory();
      if (downloads != null) return downloads.path;
    } catch (e) {
      log("failed to get the downloads directory", error: e);
    }
  } else {
    try {
      return (await getExternalStorageDirectories(
              type: StorageDirectory.downloads))!
          .first
          .path;
    } catch (_) {
      log("failed to get download directory, falling back to application storage");
    }
  }
  return (await getApplicationDocumentsDirectory()).path;
}

/// The location an attachment named [fileName] is stored at.
Future<File> _attachmentFile(String fileName) async {
  return File(
    joinPath(
        await _getAttachmentDownloadDirectory(), sanitizeFileName(fileName)),
  );
}

/// Downloads a file.
///
/// Returns true on success and false on a failure.
Future<bool> downloadFile(
  String url,
  String fileName,
  Map<String, dynamic> parameters,
) async {
  await wrapper.ensureLoggedIn();

  final saveFile = await _attachmentFile(fileName);
  var success = true;
  if (saveFile.existsSync()) {
    final shouldOverwrite = await askShouldOverwriteFile(fileName);
    if (shouldOverwrite == null) {
      return false;
    } else if (!shouldOverwrite) {
      return true;
    }
  }
  try {
    await saveFile.parent.create(recursive: true);
    final result = await wrapper.dio.get<dynamic>(
      url,
      queryParameters: parameters,
      options: dio.Options(responseType: dio.ResponseType.stream),
    );
    final sink = saveFile.openWrite();
    await sink.addStream((result.data as dio.ResponseBody).stream);
    await sink.flush();
    await sink.close();
    success = result.statusCode == 200;
  } catch (e) {
    log("failed to download file $url: $e");
    success = false;
  }

  if (!success && saveFile.existsSync()) {
    // The download was not successful, we should not keep the empty file or whatever was downloaded.
    saveFile.deleteSync();
  }

  return success;
}

/// Sends a request to the register's API.
///
/// [wrapper] itself is `@visibleForTesting`, so code outside the middleware
/// goes through here instead of reaching into it.
Future<dynamic> sendApiRequest(
  String url, {
  Map<String, Object?> args = const <String, Object?>{},
}) =>
    wrapper.send(url, args: args);

/// Uploads a file through the logged-in connection; see [Wrapper.upload].
Future<dynamic> uploadApiFile(
  String url,
  File file, {
  Map<String, Object?> fields = const {},
  String? fileName,
}) =>
    wrapper.upload(url, file, fields: fields, fileName: fileName);

Future<bool> canOpenFile(String fileName) async {
  return (await _attachmentFile(fileName)).existsSync();
}

/// Opens a downloaded attachment with the default application for its type.
///
/// Shows a snack bar if that does not work, rather than letting the failure
/// bubble up into the generic error screen.
Future<void> openFile(String fileName) async {
  final result = await openFileWithDefaultApp(
    (await _attachmentFile(fileName)).path,
  );
  if (!result.success) {
    showSnackBar(result.errorMessage!);
  }
}

/// Asks the user where to save a copy of a downloaded attachment.
///
/// [suggestedName] is what the dialog offers — the attachment's real name,
/// rather than the prefixed name it is cached under.
Future<void> saveAttachmentAs(String fileName, {String? suggestedName}) async {
  final result = await saveFileAs(
    (await _attachmentFile(fileName)).path,
    suggestedName:
        suggestedName == null ? null : sanitizeFileName(suggestedName),
  );
  // Nothing to say when the user simply closed the dialog.
  if (result.cancelled) return;
  if (result.message != null) showSnackBar(result.message!);
}

/// Puts a downloaded attachment on the clipboard.
Future<void> copyAttachmentToClipboard(String fileName) async {
  final result =
      await copyFileToClipboard((await _attachmentFile(fileName)).path);
  if (result.message != null) showSnackBar(result.message!);
}

/// Attachments we already tried to prefetch in this session.
///
/// Without this a file that cannot be downloaded would be retried on every
/// single refresh.
final _prefetchAttempted = <String>{};

@visibleForTesting
void resetPrefetchState() => _prefetchAttempted.clear();

/// Downloads attachments in the background so they can be opened offline.
///
/// Only runs when the user turned it on. Failures are ignored on purpose: this
/// is a convenience, and the attachment is still downloaded on demand when it
/// is tapped.
Future<void> prefetchAttachments(
    MiddlewareApi<AppState, AppStateBuilder, AppActions> api) async {
  if (!api.state.settingsState.prefetchAttachments) return;
  if (api.state.noInternet || api.state.isDemo) return;
  if (!api.state.loginState.loggedIn) return;

  Future<void> fetch(
    String uniqueName,
    String url,
    Map<String, dynamic> parameters,
    Future<void> Function(bool success) onDone,
  ) async {
    if (!_prefetchAttempted.add(uniqueName)) return;
    if (await canOpenFile(uniqueName)) {
      await onDone(true);
      return;
    }
    final success = await downloadFile(url, uniqueName, parameters);
    await onDone(success);
  }

  for (final message in api.state.messagesState.messages) {
    for (final attachment in message.attachments) {
      await fetch(
        attachment.uniqueName,
        "${wrapper.baseAddress}api/message/messageSubmissionDownloadEntry",
        <String, dynamic>{
          "messageId": attachment.messageId,
          "submissionId": attachment.id,
        },
        (success) => api.actions.messagesActions.fileAvailable(
          attachment.rebuild((b) => b..fileAvailable = success),
        ),
      );
    }
  }

  for (final day in api.state.calendarState.days.values) {
    for (final hour in day.hours) {
      for (final content in hour.lessonContents) {
        for (final submission in content.submissions) {
          if (!submission.isFile) continue;
          await fetch(
            submission.uniqueName,
            "${wrapper.baseAddress}api/lessonContent/lessonContentSubmissionDownloadEntry",
            <String, dynamic>{
              "parentId": submission.lessonContentId,
              "submissionId": submission.id,
            },
            (success) => api.actions.calendarActions.fileAvailable(
              submission.rebuild((b) => b..fileAvailable = success),
            ),
          );
        }
      }
    }
  }

  for (final day in api.state.dashboardState.allDays ?? const <Day>[]) {
    for (final homework in day.homework) {
      for (final submission
          in homework.gradeGroupSubmissions ?? const <GradeGroupSubmission>[]) {
        if (!submission.isFile) continue;
        await fetch(
          submission.uniqueName,
          "${wrapper.baseAddress}api/gradeGroup/gradeGroupSubmissionDownloadEntry",
          <String, dynamic>{
            "submissionId": submission.id,
            "parentId": submission.gradeGroupId,
          },
          (success) => api.actions.dashboardActions.attachmentReady(
            submission.rebuild((b) => b..fileAvailable = success),
          ),
        );
      }
    }
  }
}

Future<bool?> askShouldOverwriteFile(String fileName) async {
  return navigatorKey!.currentState!.push<bool>(
    DialogRoute(
      builder: (context) {
        return InfoDialog(
          title: Text(tr("Datei existiert bereits")),
          content: Text(
            tr(
                "Die Datei \"{0}\" ist bereits im Downloads-Ordner vorhanden.\n\n"
                "Wenn die Datei erneut heruntergeladen wird, wird die bestehende Datei ersetzt.",
                [fileName]),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr("Bestehende Datei verwenden")),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr("Erneut herunterladen")),
            ),
          ],
        );
      },
      context: navigatorKey!.currentContext!,
    ),
  );
}
