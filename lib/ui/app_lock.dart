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

/// The app lock (#38, after the biometric lock of Tobias Bucci's fork): the
/// app opens behind a curtain that only the device's fingerprint, face or
/// Windows Hello lifts — at the start and after a minute away.
library;

import 'package:dr/i18n.dart';
import 'dart:developer';

import 'package:biometric_storage/biometric_storage.dart';
import 'package:dr/actions/app_actions.dart';
import 'package:dr/actions/login_actions.dart';
import 'package:dr/app_state.dart';
import 'package:dr/main.dart' show actions;
import 'package:flutter/material.dart';
import 'package:flutter_built_redux/flutter_built_redux.dart';

class AppLock {
  AppLock._();

  static const _storageName = "dr_app_lock";

  /// Set when the lock was just switched on in the settings (after a
  /// successful check): the open app is not locked right away.
  static var skipNextLock = false;

  /// Whether this device can lock the app at all, and why not.
  static Future<String?> unavailableReason() async {
    try {
      final response = await BiometricStorage().canAuthenticate();
      return switch (response) {
        CanAuthenticateResponse.success => null,
        CanAuthenticateResponse.errorNoBiometricEnrolled => tr(
            "Auf diesem Gerät ist kein Fingerabdruck, Gesicht oder Windows Hello "
            "eingerichtet."),
        CanAuthenticateResponse.errorNoHardware ||
        CanAuthenticateResponse.errorHwUnavailable =>
          tr("Dieses Gerät kann nicht biometrisch entsperren."),
        _ => tr("Die Entsperrung ist auf diesem Gerät nicht verfügbar."),
      };
    } catch (e) {
      log("canAuthenticate failed", error: e);
      return tr("Die Entsperrung ist auf diesem Gerät nicht verfügbar.");
    }
  }

  /// Asks the system to confirm it is the owner. True when it is.
  static Future<bool> authenticate() async {
    try {
      final storage = await BiometricStorage().getStorage(
        _storageName,
        options: StorageFileInitOptions(
          authenticationValidityDurationSeconds: -1,
        ),
        promptInfo: PromptInfo(
          androidPromptInfo: AndroidPromptInfo(
            title: tr("Digitales Register entsperren"),
            negativeButton: tr("Abbrechen"),
          ),
        ),
      );
      final value = await storage.read();
      if (value == null) await storage.write("locked");
      return true;
    } on AuthException catch (e) {
      log("app lock: ${e.code}");
      return false;
    } catch (e) {
      log("app lock failed", error: e);
      return false;
    }
  }
}

/// Covers the app while it is locked.
class AppLockGate extends StatefulWidget {
  const AppLockGate({super.key, required this.child});

  final Widget child;

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  /// Away for this long, and the app locks again.
  static const _relockAfter = Duration(minutes: 1);

  var _locked = true;
  var _asking = false;
  var _failures = 0;
  DateTime? _awaySince;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final away = _awaySince;
      _awaySince = null;
      if (away != null && DateTime.now().difference(away) >= _relockAfter) {
        setState(() => _locked = true);
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _awaySince ??= DateTime.now();
    }
  }

  Future<void> _unlock() async {
    if (_asking) return;
    setState(() => _asking = true);
    final ok = await AppLock.authenticate();
    if (!mounted) return;
    setState(() {
      _asking = false;
      if (ok) {
        _locked = false;
        _failures = 0;
      } else {
        _failures++;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return StoreConnection<AppState, AppActions, bool>(
      connect: (state) =>
          state.settingsState.appLockEnabled && state.loginState.loggedIn,
      builder: (context, enabled, _) {
        if (enabled && _locked && AppLock.skipNextLock) {
          AppLock.skipNextLock = false;
          _locked = false;
        }
        if (!enabled || !_locked) return widget.child;
        if (!_asking && _failures == 0) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
        }
        final theme = Theme.of(context);
        return Stack(
          children: [
            // Kept alive underneath, so nothing reloads after unlocking.
            Offstage(child: widget.child),
            Positioned.fill(
              child: Material(
                color: theme.scaffoldBackgroundColor.a < 0.5
                    ? theme.colorScheme.surface
                    : theme.scaffoldBackgroundColor,
                child: SafeArea(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.lock_outline,
                              size: 72, color: theme.colorScheme.primary),
                          const SizedBox(height: 16),
                          Text(tr("Digitales Register ist gesperrt"),
                              textAlign: TextAlign.center,
                              style: theme.textTheme.headlineSmall),
                          const SizedBox(height: 24),
                          FilledButton.icon(
                            onPressed: _asking ? null : _unlock,
                            icon: const Icon(Icons.fingerprint),
                            label: Text(tr("Entsperren")),
                          ),
                          if (_failures >= 3) ...[
                            const SizedBox(height: 24),
                            Text(
                              tr("Klappt es nicht? Du kannst dich abmelden – die "
                                  "Sperre ist dann aus, und du meldest dich mit "
                                  "deinem Passwort neu an."),
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodySmall,
                            ),
                            TextButton(
                              onPressed: () {
                                actions.settingsActions
                                    .setAppLockEnabled(false);
                                actions.loginActions.logout(LogoutPayload(
                                  (b) => b
                                    ..hard = true
                                    ..forced = false,
                                ));
                                setState(() {
                                  _locked = false;
                                  _failures = 0;
                                });
                              },
                              child: Text(tr("Abmelden")),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
