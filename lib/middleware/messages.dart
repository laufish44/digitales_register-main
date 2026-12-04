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

final _messagesMiddleware =
    MiddlewareBuilder<AppState, AppStateBuilder, AppActions>()
      ..add(MessagesActionsNames.load, _loadMessages)
      ..add(MessagesActionsNames.loaded, _prefetchMessageAttachments)
      ..add(MessagesActionsNames.markAsRead, _markAsRead)
      ..add(MessagesActionsNames.openFile, _openFile)
      ..add(MessagesActionsNames.saveFileAs, _saveMessageFileAs)
      ..add(MessagesActionsNames.copyFile, _copyMessageFile)
      ..add(MessagesActionsNames.archiveMessage, _archiveMessage)
      ..add(MessagesActionsNames.reply, _replyMessage);

/// `api/message/reply`, the website's "Stimme zu" / "Stimme nicht zu" and
/// "Bestätigen", with the name as signature where one is asked for (#39):
/// `{messageId, response: {signature, response}}`, as the website sends it.
Future<void> _replyMessage(
    MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
    ActionHandler next,
    Action<ReplyPayload> action) async {
  final matches = api.state.messagesState.messages
      .where((m) => m.id == action.payload.messageId);
  if (api.state.noInternet ||
      matches.isEmpty ||
      !matches.first.canReply ||
      matches.first.replying ||
      (matches.first.awaitsSignature &&
          (action.payload.signature?.trim().isEmpty ?? true))) {
    return;
  }
  await next(action);
  final dynamic response = await wrapper.send(
    "api/message/reply",
    args: {
      "messageId": action.payload.messageId,
      "response": {
        if (action.payload.signature != null)
          "signature": action.payload.signature,
        if (action.payload.response != null)
          "response": action.payload.response,
      },
    },
  );
  final map = getMap(response);
  final error = map?["error"];
  final accepted = response != null &&
      response != false &&
      !(error != null && error != false && error != 0 && error != "") &&
      map?["success"] != false &&
      map?["success"] != 0;
  await api.actions.messagesActions.replyDone(ReplyPayload(
    messageId: action.payload.messageId,
    response: action.payload.response,
    signature: action.payload.signature,
    accepted: accepted,
  ));
  if (!accepted) {
    showSnackBar(tr("Die Antwort konnte nicht gesendet werden."));
    return;
  }
  await api.actions.messagesActions.load();
}

/// `api/message/archiveMessage` with `archiveType` 1 archives, 2 restores —
/// what the register's website sends (#37; found in the fork by Tobias Bucci).
Future<void> _archiveMessage(
    MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
    ActionHandler next,
    Action<int> action) async {
  final matches =
      api.state.messagesState.messages.where((m) => m.id == action.payload);
  final message = matches.isEmpty ? null : matches.first;
  if (api.state.noInternet ||
      message == null ||
      message.archiving ||
      !(message.canArchive || message.canUnarchive)) {
    return;
  }
  await next(action);
  final archive = !message.archived;
  final dynamic response = await wrapper.send(
    "api/message/archiveMessage",
    args: {"messageId": action.payload, "archiveType": archive ? 1 : 2},
  );
  final map = getMap(response);
  final error = map?["error"];
  final failed = response == null ||
      response == false ||
      map?["success"] == false ||
      map?["success"] == 0 ||
      (error != null && error != false && error != 0 && error != "");
  if (failed) {
    await api.actions.messagesActions.archiveMessageFailed(action.payload);
    showSnackBar(archive
        ? tr("Die Mitteilung konnte nicht archiviert werden.")
        : tr("Die Mitteilung konnte nicht wiederhergestellt werden."));
    return;
  }
  await api.actions.messagesActions.archivedMessage(
    ArchiveMessageResult(messageId: action.payload, archived: archive),
  );
  showSnackBar(archive ? tr("Archiviert") : tr("Wiederhergestellt"));
  // The register knows which folder a restored message belongs in.
  await api.actions.messagesActions.load();
}

Future<void> _prefetchMessageAttachments(
    MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
    ActionHandler next,
    Action<List> action) async {
  await next(action);
  unawaited(prefetchAttachments(api));
}

Future<void> _loadMessages(
    MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
    ActionHandler next,
    Action<void> action) async {
  if (api.state.noInternet) return;
  await next(action);
  final dynamic response = await wrapper.send("api/message/getMyMessages");
  if (response != null) {
    await api.actions.messagesActions.loaded(response as List);
  }
}

/// Makes sure the attachment is on disk, downloading it if it is not.
///
/// Returns false when it could not be fetched; the caller then does nothing,
/// because [downloadFile] has already told the user what went wrong.
Future<bool> _ensureMessageAttachment(
  MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
  MessageAttachmentFile attachment,
) async {
  if (attachment.fileAvailable && await canOpenFile(attachment.uniqueName)) {
    return true;
  }

  await api.actions.messagesActions.downloadFile(attachment);
  final success = await downloadFile(
    "${wrapper.baseAddress}api/message/messageSubmissionDownloadEntry",
    attachment.uniqueName,
    <String, dynamic>{
      "messageId": attachment.messageId,
      "submissionId": attachment.id,
    },
  );
  await api.actions.messagesActions
      .fileAvailable(attachment.rebuild((b) => b..fileAvailable = success));
  return success;
}

Future<void> _openFile(MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
    ActionHandler next, Action<MessageAttachmentFile> action) async {
  await next(action);
  if (!await _ensureMessageAttachment(api, action.payload)) return;
  await openFile(action.payload.uniqueName);
}

Future<void> _saveMessageFileAs(
    MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
    ActionHandler next,
    Action<MessageAttachmentFile> action) async {
  await next(action);
  if (!await _ensureMessageAttachment(api, action.payload)) return;
  await saveAttachmentAs(
    action.payload.uniqueName,
    // The cached copy is named `msg_<id>_<id>_<name>` so attachments of
    // different messages cannot collide; the user should get the real name.
    suggestedName: action.payload.originalName,
  );
}

Future<void> _copyMessageFile(
    MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
    ActionHandler next,
    Action<MessageAttachmentFile> action) async {
  await next(action);
  if (!await _ensureMessageAttachment(api, action.payload)) return;
  await copyAttachmentToClipboard(action.payload.uniqueName);
}

Future<void> _markAsRead(
    MiddlewareApi<AppState, AppStateBuilder, AppActions> api,
    ActionHandler next,
    Action<int> action) async {
  await next(action);
  // The message was opened: its notification has done its job (#25).
  for (final n
      in api.state.notificationState.notifications ?? const <Notification>[]) {
    if (n.type == "message" && n.objectId == action.payload) {
      unawaited(LocalNotificationService.cancel(n.id));
    }
  }
  final dynamic response = await wrapper.send(
    "api/message/markAsRead",
    args: {"messageId": action.payload},
  );

  // The server decides whether the message counts as read - for messages that
  // still need an answer or a signature it does not hand out a timestamp.
  // Adopting its answer keeps the app from showing a message as read that the
  // next refresh would flag again.
  final timestamp = getString(getMap(response)?["timeReadTimeStamp"]);
  await api.actions.messagesActions.markedAsRead(
    MarkedAsReadPayload(
      (b) => b
        ..id = action.payload
        ..timeRead = timestamp == null ? null : UtcDateTime.tryParse(timestamp),
    ),
  );
}
