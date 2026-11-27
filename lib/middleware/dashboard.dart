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

final _dashboardMiddleware = MiddlewareBuilder<AppState, AppStateBuilder,
    AppActions>()
  ..add(DashboardActionsNames.load, _loadDays)
  ..add(DashboardActionsNames.switchFuture, _switchFuture)
  ..add(DashboardActionsNames.addReminder, _addReminder)
  ..add(DashboardActionsNames.editReminder, _editReminder)
  ..add(DashboardActionsNames.deleteHomework, _deleteHomework)
  ..add(DashboardActionsNames.toggleDone, _toggleDone)
  ..add(DashboardActionsNames.openAttachment, _openAttachment)
  ..add(DashboardActionsNames.saveAttachmentAs, _saveAttachmentAs)
  ..add(DashboardActionsNames.copyAttachment, _copyAttachment)
  ..add(SettingsActionsNames.markNotSeenDashboardEntries, _markNotSeenEntries);

Future<void> _loadDays(MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
    ActionHandler next, Action<bool> action) async {
  if (api.state.noInternet) return;

  await next(action);
  final dynamic data = await wrapper.send("api/student/dashboard/dashboard",
      args: {"viewFuture": action.payload});

  if (data is! List) {
    await api.actions.dashboardActions.notLoaded();
    return;
  }
  await api.actions.dashboardActions.loaded(
    DaysLoadedPayload(
      (b) => b
        ..data = data
        ..future = action.payload
        ..markNewOrChangedEntries =
            api.state.settingsState.dashboardMarkNewOrChangedEntries
        ..deduplicateEntries =
            api.state.settingsState.dashboardDeduplicateEntries,
    ),
  );
}

Future<void> _switchFuture(
    MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
    ActionHandler next,
    Action<void> action) async {
  await next(action);
  await api.actions.dashboardActions.load(api.state.dashboardState.future);
}

Future<void> _addReminder(
    MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
    ActionHandler next,
    Action<AddReminderPayload> action) async {
  await next(action);
  final dynamic result = await wrapper.send(
    "api/student/dashboard/save_reminder",
    args: {
      "date": DateFormat("yyyy-MM-dd").format(action.payload.date),
      "text": action.payload.msg,
    },
  );
  if (result == null && !wrapper.noInternet) {
    showSnackBar(tr("Beim Speichern ist ein Fehler aufgetreten"));
    return;
  }
  await api.actions.dashboardActions.homeworkAdded(
    HomeworkAddedPayload(
      (b) => b
        ..data = result
        ..date = action.payload.date,
    ),
  );
}

/// The register has no way to change a reminder, so the new text is saved as a
/// new one first and only then the old one is deleted — a failure leaves the
/// old reminder as it was rather than losing it. A ticked reminder stays
/// ticked.
Future<void> _editReminder(
    MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
    ActionHandler next,
    Action<EditReminderPayload> action) async {
  await next(action);
  final old = action.payload.reminder;
  final dynamic result = await wrapper.send(
    "api/student/dashboard/save_reminder",
    args: {
      "date": DateFormat("yyyy-MM-dd").format(action.payload.date),
      "text": action.payload.msg,
    },
  );
  final saved = getMap(result);
  if (saved == null || saved["id"] == null) {
    if (!wrapper.noInternet) {
      showSnackBar(tr("Die Erinnerung konnte nicht geändert werden"));
    }
    return;
  }
  await api.actions.dashboardActions.homeworkAdded(
    HomeworkAddedPayload(
      (b) => b
        ..data = saved
        ..date = action.payload.date,
    ),
  );
  await api.actions.dashboardActions.deleteHomework(old);
  if (old.checked) {
    await api.actions.dashboardActions.toggleDone(
      ToggleDonePayload(
        (b) => b
          ..homeworkId = getInt(saved["id"])
          ..type = old.type.name
          ..done = true,
      ),
    );
  }
}

Future<void> _deleteHomework(
    MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
    ActionHandler next,
    Action<Homework> action) async {
  final dynamic result = await wrapper.send(
    "api/student/dashboard/delete_reminder",
    args: {
      "id": action.payload.id,
    },
  );
  if (result != null && result["success"] == true) {
    await next(action);
  } else if (!wrapper.noInternet) {
    showSnackBar(tr("Beim Speichern ist ein Fehler aufgetreten"));
  }
}

Future<void> _toggleDone(
    MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
    ActionHandler next,
    Action<ToggleDonePayload> action) async {
  await next(action);
  final dynamic result = await wrapper.send(
    "api/student/dashboard/toggle_reminder",
    args: {
      "id": action.payload.homeworkId,
      "type": action.payload.type,
      "value": action.payload.done,
    },
  );
  if (result != null && result["success"] == true) {
    // duplicate - protection from multiple, failing and not failing requests
    // TODO: Does this even work??
    await next(action);
  } else {
    await next(
      Action<ToggleDonePayload>(
        DashboardActionsNames.toggleDone.name,
        ToggleDonePayload(
          (b) => b
            ..homeworkId = action.payload.homeworkId
            ..type = action.payload.type
            ..done = !action.payload.done,
        ),
      ),
    );
    if (!wrapper.noInternet) {
      showSnackBar(tr("Beim Speichern ist ein Fehler aufgetreten"));
    }
  }
}

Future<void> _markNotSeenEntries(
    MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
    ActionHandler next,
    Action<bool> action) async {
  if (!action.payload) {
    await api.actions.dashboardActions.markAllAsSeen();
  }
  await next(action);
}

/// Makes sure the attachment is on disk, downloading it if it is not.
Future<bool> _ensureDashboardAttachment(
  MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
  GradeGroupSubmission submission,
) async {
  if (submission.fileAvailable && await canOpenFile(submission.uniqueName)) {
    return true;
  }

  await api.actions.dashboardActions.downloadAttachment(submission);
  final success = await downloadFile(
    "${wrapper.baseAddress}api/gradeGroup/gradeGroupSubmissionDownloadEntry",
    submission.uniqueName,
    <String, dynamic>{
      "submissionId": submission.id,
      "parentId": submission.gradeGroupId,
    },
  );
  await api.actions.dashboardActions
      .attachmentReady(submission.rebuild((b) => b..fileAvailable = success));
  return success;
}

Future<void> _openAttachment(
    MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
    ActionHandler next,
    Action<GradeGroupSubmission> action) async {
  await next(action);
  if (!await _ensureDashboardAttachment(api, action.payload)) return;
  await openFile(action.payload.uniqueName);
}

Future<void> _saveAttachmentAs(
    MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
    ActionHandler next,
    Action<GradeGroupSubmission> action) async {
  await next(action);
  if (!await _ensureDashboardAttachment(api, action.payload)) return;
  await saveAttachmentAs(
    action.payload.uniqueName,
    suggestedName: action.payload.originalName,
  );
}

Future<void> _copyAttachment(
    MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
    ActionHandler next,
    Action<GradeGroupSubmission> action) async {
  await next(action);
  if (!await _ensureDashboardAttachment(api, action.payload)) return;
  await copyAttachmentToClipboard(action.payload.uniqueName);
}
