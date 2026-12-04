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
import 'dart:io';

import 'package:app_links/app_links.dart';
import 'package:built_redux/built_redux.dart';
import 'package:dr/actions/app_actions.dart';
import 'package:dr/app_state.dart';
import 'package:dr/background/windows_autostart.dart';
import 'package:dr/background/windows_background.dart';
import 'package:dr/background/windows_window.dart';
import 'package:dr/container/change_email_container.dart';
import 'package:dr/container/home_page.dart';
import 'package:dr/container/login_page.dart';
import 'package:dr/container/notifications_page_container.dart';
import 'package:dr/container/pass_reset_container.dart';
import 'package:dr/container/profile_container.dart';
import 'package:dr/container/request_pass_reset_container.dart';
import 'package:dr/container/settings_page.dart';
import 'package:dr/desktop.dart';
import 'package:dr/diagnostics.dart';
import 'package:dr/i18n.dart';
import 'package:dr/middleware/middleware.dart';
import 'package:dr/extras.dart' show ExtrasOfSettings, extraPlannedAbsences;
import 'package:dr/planned_absences_runner.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:dr/reducer/reducer.dart';
import 'package:dr/remote_config.dart';
import 'package:dr/theme.dart';
import 'package:dr/ui/app_lock.dart';
import 'package:dr/ui/grade_calculator.dart';
import 'package:dr/ui/grades_chart_page.dart';
import 'package:dr/ui/mini_window.dart';
import 'package:dr/util.dart';
import 'package:dr/windows_data_migration.dart';
import 'package:dynamic_theme/dynamic_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_built_redux/flutter_built_redux.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:responsive_scaffold/responsive_scaffold.dart';

GlobalKey<NavigatorState>? navigatorKey;
GlobalKey<NavigatorState> nestedNavKey = GlobalKey();
GlobalKey<ResponsiveScaffoldState<Pages>>? scaffoldKey;
GlobalKey<ScaffoldMessengerState>? scaffoldMessengerKey;

typedef SingleArgumentVoidCallback<T> = void Function(T arg);

// Actions are now global (although this doesn't seem to be the case in the official example).
// This way it is easier for ui code to dispatch actions.
// TODO: This is actually a bad idea for testing. It should be removed again.
final AppActions actions = AppActions();

Future<void> main(List<String> args) async {
  if (Platform.isWindows && args.contains(backgroundModeFlag)) {
    // Started by the autostart entry: no UI, just poll and notify.
    await runWindowsBackgroundService();
    return;
  }

  final binding = WidgetsFlutterBinding.ensureInitialized();
  binding.deferFirstFrame();
  // Before anything reads its data: 8.6.0 looked in a new folder (#7).
  await recoverDataFromOldFolder();
  if (Platform.isWindows) {
    // Lets the background service know it can stay quiet while we are open.
    unawaited(announceAppIsRunning());
    // Ctrl+W closes the window, as in most Windows programs (#14). A global
    // handler, so it works whatever has the focus.
    HardwareKeyboard.instance.addHandler((event) {
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.keyW &&
          HardwareKeyboard.instance.isControlPressed &&
          !HardwareKeyboard.instance.isAltPressed &&
          !HardwareKeyboard.instance.isShiftPressed) {
        closeMainWindow();
        return true;
      }
      // Ctrl+Shift+M: the mini window and back.
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.keyM &&
          HardwareKeyboard.instance.isControlPressed &&
          HardwareKeyboard.instance.isShiftPressed &&
          !HardwareKeyboard.instance.isAltPressed) {
        toggleMiniWindow();
        return true;
      }
      return false;
    });
  }
  try {
    packageInfo = await PackageInfo.fromPlatform();
  } catch (_) {
    packageInfo = PackageInfo(
      appName: "Unknown",
      packageName: "Unknown",
      version: "Unknown",
      buildNumber: "Unknown",
    );
  }
  // The language (#35) before the first text is built; the stored settings
  // confirm or change it once they are loaded.
  await applyRememberedLanguage();
  followDeviceLanguage();
  await initializeDateFormatting();
  // The school calendar and notices fetched last time, in place before the
  // state is loaded (see remote_config.dart).
  await RemoteConfig.loadCached();
  await Diagnostics.start(version: appVersion);
  navigatorKey = GlobalKey();
  scaffoldKey = GlobalKey();
  scaffoldMessengerKey = GlobalKey();
  secureStorage = getFlutterSecureStorage();
  final store = Store<AppState, AppStateBuilder, AppActions>(
    appReducerBuilder.build(),
    AppState(),
    actions,
    middleware: middleware(),
  );
  runApp(RegisterApp(store: store));
  // Planned absences (#30) that are due go out through the app's own
  // connection while it is open.
  startPlannedAbsenceTimer(
    (path, args) => sendApiRequest(path, args: args),
    ready: () => store.state.loginState.loggedIn && !store.state.noInternet,
    switchedOn: () =>
        store.state.settingsState.hasExtra(extraPlannedAbsences),
    onEntered: (_) => store.actions.absencesActions.load(),
  );
  unawaited(schedulePlannedAbsenceWakeups());
  WidgetsBinding.instance.addPostFrameCallback(
    (_) async {
      binding.allowFirstFrame();
      Uri? uri;
      if (Platform.isAndroid) {
        final appLinks = AppLinks();
        uri = await appLinks.getInitialLink();
        appLinks.uriLinkStream.listen((event) {
          store.actions.start(event);
        });
      }
      unawaited(store.actions.start(uri));
      WidgetsBinding.instance.addObserver(
        LifecycleObserver(
          store.actions.restarted.call,
          // this might not finish in time:
          store.actions.saveState.call,
          // Back in front while marked offline: look again right away,
          // however short the absence was.
          onResume: () {
            if (store.state.noInternet) store.actions.refreshNoInternet();
          },
        ),
      );
    },
  );
}

class RegisterApp extends StatelessWidget {
  const RegisterApp({
    super.key,
    required this.store,
  });

  final Store<AppState, AppStateBuilder, AppActions> store;

  @override
  Widget build(BuildContext context) {
    return ReduxProvider(
      store: store,
      child: Listener(
        onPointerDown: (_) => store.actions.loginActions.updateLogout(),
        // The chosen preset is read from the store here so that changing it
        // rebuilds DynamicTheme with a new `data` callback, which makes it
        // recompute the theme (see DynamicThemeState.didUpdateWidget).
        child: StoreConnection<AppState, AppActions, String>(
          connect: (state) => state.settingsState.themePreset,
          builder: (context, presetId, actions) =>
              ValueListenableBuilder<String>(
            valueListenable: languageSetting,
            builder: (context, language, _) {
              // #35: a changed language takes effect for every text built from
              // now on; the widgets already built are built again.
              if (applyLanguage(language)) {
                WidgetsBinding.instance
                    .addPostFrameCallback((_) => rebuildAllWidgets());
              }
              return DynamicTheme(
                data: (brightness, overridePlatform) {
                  TargetPlatform? platform;
                  if (overridePlatform && Platform.isAndroid) {
                    platform = TargetPlatform.iOS;
                  }
                  return themePresetById(presetId).build(brightness, platform);
                },
                themedWidgetBuilder: (context, theme) => MaterialApp(
                  localizationsDelegates: const [
                    GlobalCupertinoLocalizations.delegate,
                    GlobalMaterialLocalizations.delegate,
                    GlobalWidgetsLocalizations.delegate,
                  ],
                  locale: Locale(currentLanguage),
                  supportedLocales: const [
                    Locale("de"),
                    Locale("en"),
                    Locale("it"),
                  ],
                  navigatorKey: navigatorKey,
                  scaffoldMessengerKey: scaffoldMessengerKey,
                  initialRoute: "/",
                  onGenerateRoute: (RouteSettings settings) {
                    final List<String> pathElements = settings.name!.split("/");
                    if (pathElements[0] != "") return null;
                    switch (pathElements[1]) {
                      case "":
                        return MaterialPageRoute<void>(
                          settings: settings,
                          builder: (_) => HomePage(),
                        );
                      case "login":
                        return MaterialPageRoute<void>(
                          settings: settings,
                          builder: (_) => LoginPage(),
                        );
                      case "request_pass_reset":
                        return MaterialPageRoute<void>(
                          settings: settings,
                          builder: (_) => RequestPassResetContainer(),
                        );
                      case "pass_reset":
                        return MaterialPageRoute<void>(
                          settings: settings,
                          builder: (_) => PassResetContainer(),
                        );
                      case "change_email":
                        return MaterialPageRoute<void>(
                          settings: settings,
                          builder: (_) => ChangeEmailContainer(),
                        );
                      case "profile":
                        return MaterialPageRoute<void>(
                          settings: settings,
                          builder: (_) => ProfileContainer(),
                        );
                      case "notifications":
                        return MaterialPageRoute<void>(
                          settings: settings,
                          builder: (_) => NotificationPageContainer(),
                          fullscreenDialog: true,
                        );
                      case "gradesChart":
                        return MaterialPageRoute<void>(
                          settings: settings,
                          builder: (_) => const GradesChartPage(),
                          fullscreenDialog: true,
                        );
                      case "gradeCalculator":
                        return MaterialPageRoute<void>(
                          settings: settings,
                          builder: (_) => const GradeCalculator(),
                          fullscreenDialog: true,
                        );
                      case "settings":
                        return MaterialPageRoute<void>(
                          settings: settings,
                          builder: (_) => SettingsPageContainer(),
                          fullscreenDialog: true,
                        );
                      default:
                        throw Exception("Unknown Route ${pathElements[1]}");
                    }
                  },
                  theme: theme,
                  debugShowCheckedModeBanner: false,
                  // The mini window (Windows) lies over the app, which stays
                  // alive underneath so nothing is lost when going back.
                  builder: (context, child) {
                    Widget app = ValueListenableBuilder<bool>(
                      valueListenable: miniWindow,
                      builder: (context, mini, _) => Stack(
                        children: [
                          Offstage(offstage: mini, child: child),
                          if (mini)
                            const Positioned.fill(child: MiniWindowView()),
                        ],
                      ),
                    );
                    // The glass design (#38) needs its light under everything.
                    if (themePresetById(presetId).glass) {
                      app = GlassBackdrop(child: app);
                    }
                    return AppLockGate(child: app);
                  },
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class LifecycleObserver with WidgetsBindingObserver {
  final VoidCallback onForeground;
  final VoidCallback onBackground;

  LifecycleObserver(this.onForeground, this.onBackground, {this.onResume});

  /// Every return to the app, also after a moment away.
  final VoidCallback? onResume;

  /// How long the app has to be out of view before coming back refreshes it
  /// (#9). Switching to another window for a moment does not.
  static const refreshAfter = Duration(minutes: 5);

  /// Since when the app is in the background (Android) or without focus,
  /// minimised or hidden (Windows). Null while it is in front.
  DateTime? _awaySince;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    Diagnostics.log("app", "Zustand: ${state.name}");
    if (state == AppLifecycleState.resumed) {
      final awaySince = _awaySince;
      _awaySince = null;
      if (awaySince != null &&
          DateTime.now().difference(awaySince) >= refreshAfter) {
        onForeground();
      } else if (awaySince != null) {
        onResume?.call();
      }
    } else {
      _awaySince ??= DateTime.now();
    }
    if (state == AppLifecycleState.paused) {
      onBackground();
    }
  }
}

/// Utility to show a global Snack Bar
void showSnackBar(String message) {
  Diagnostics.log("meldung", message);
  scaffoldMessengerKey!.currentState!.showSnackBar(
    SnackBar(
      content: Text(message),
    ),
  );
}

/*
ThemeData _getDarkTheme(MaterialColor primarySwatch) {
  final colorScheme = ColorScheme(
    primary: primarySwatch,
    primaryVariant: primarySwatch[700],
    secondary: primarySwatch,
    secondaryVariant: primarySwatch[700],
    surface: Colors.grey[800],
    background: Colors.grey[700],
    error: Colors.red[700],
    onPrimary: Colors.white,
    onSecondary: Colors.white,
    onSurface: Colors.white,
    onBackground: Colors.white,
    onError: Colors.black,
    brightness: Brightness.dark,
  );
  return ThemeData(
    brightness: Brightness.dark,
    primarySwatch: primarySwatch,
    primaryColor: primarySwatch,
    primaryColorLight: primarySwatch[100],
    primaryColorDark: primarySwatch[700],
    toggleableActiveColor: primarySwatch[600],
    accentColor: primarySwatch[500],
    secondaryHeaderColor: primarySwatch[200],
    backgroundColor: primarySwatch[200],
    indicatorColor: primarySwatch[500],
    buttonColor: primarySwatch[600],
    colorScheme: colorScheme,
  );
}
*/
