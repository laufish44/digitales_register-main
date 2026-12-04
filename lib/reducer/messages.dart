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
import 'package:built_redux/built_redux.dart';
import 'package:collection/collection.dart' show IterableExtension;
import 'package:dr/actions/messages_actions.dart';
import 'package:dr/actions/routing_actions.dart';
import 'package:dr/app_state.dart';
import 'package:dr/data.dart';
import 'package:dr/utc_date_time.dart';
import 'package:dr/util.dart';

final messagesReducerBuilder = NestedReducerBuilder<AppState, AppStateBuilder,
    MessagesState, MessagesStateBuilder>(
  (s) => s.messagesState,
  (b) => b.messagesState,
)
  ..add(MessagesActionsNames.loaded, _loaded)
  ..add(RoutingActionsNames.showMessage, _showMessage)
  ..add(MessagesActionsNames.fileAvailable, _fileAvailable)
  ..add(MessagesActionsNames.downloadFile, _downloadFile)
  ..add(MessagesActionsNames.markAsRead, _markAsRead)
  ..add(MessagesActionsNames.markedAsRead, _markedAsRead)
  ..add(MessagesActionsNames.archiveMessage,
      (s, a, b) => _setArchiving(s, a.payload, b, true))
  ..add(MessagesActionsNames.archiveMessageFailed,
      (s, a, b) => _setArchiving(s, a.payload, b, false))
  ..add(MessagesActionsNames.archivedMessage, _archived)
  ..add(MessagesActionsNames.reply, (s, a, b) {
    final index = s.messages.indexWhere((m) => m.id == a.payload.messageId);
    if (index == -1) return;
    b.messages[index] = s.messages[index].rebuild((b) => b..replying = true);
  })
  ..add(MessagesActionsNames.replyDone, (s, a, b) {
    final index = s.messages.indexWhere((m) => m.id == a.payload.messageId);
    if (index == -1) return;
    b.messages[index] = s.messages[index].rebuild((m) {
      m.replying = false;
      if (a.payload.accepted) {
        final signature = a.payload.signature;
        m
          ..needsResponse = false
          ..needsSignature = false
          ..response = a.payload.response ?? m.response
          ..responseSignature = signature ?? m.responseSignature
          ..historyString = switch (a.payload.response) {
            "agree" => tr("Mit „Stimme zu“ beantwortet."),
            "not_agree" => tr("Mit „Stimme nicht zu“ beantwortet."),
            _ => tr("Bestätigt mit „{0}“.", [signature ?? ""]),
          };
      }
    });
  });

void _setArchiving(
    MessagesState state, int id, MessagesStateBuilder builder, bool value) {
  final index = state.messages.indexWhere((m) => m.id == id);
  if (index == -1) return;
  builder.messages[index] =
      state.messages[index].rebuild((b) => b..archiving = value);
}

void _archived(MessagesState state, Action<ArchiveMessageResult> action,
    MessagesStateBuilder builder) {
  final index =
      state.messages.indexWhere((m) => m.id == action.payload.messageId);
  if (index == -1) return;
  final archived = action.payload.archived;
  builder.messages[index] = state.messages[index].rebuild(
    (b) => b
      ..archiving = false
      ..archived = archived
      // Restored: back where it came from until the reload says otherwise.
      ..incoming = !archived && (b.toUserId ?? 0) > 0,
  );
}

void _loaded(
    MessagesState state, Action<List> action, MessagesStateBuilder builder) {
  return builder.replace(
    tryParse(
      action.payload,
      (List<dynamic> payload) => _parseMessages(payload, state),
    ),
  );
}

void _showMessage(
    MessagesState state, Action<int> action, MessagesStateBuilder builder) {
  builder.showMessage = action.payload;
}

void _downloadFile(MessagesState state, Action<MessageAttachmentFile> action,
    MessagesStateBuilder builder) {
  final messageIndex =
      state.messages.indexWhere((m) => m.id == action.payload.messageId);
  builder.messages[messageIndex] = builder.messages[messageIndex].rebuild(
    (b) {
      final attachmentIndex =
          b.attachments.build().indexWhere((a) => a.id == action.payload.id);
      b.attachments[attachmentIndex] = b.attachments[attachmentIndex].rebuild(
        (b) => b..downloading = true,
      );
    },
  );
}

void _fileAvailable(MessagesState state, Action<MessageAttachmentFile> action,
    MessagesStateBuilder builder) {
  final messageIndex =
      state.messages.indexWhere((m) => m.id == action.payload.messageId);
  builder.messages[messageIndex] = builder.messages[messageIndex].rebuild(
    (b) {
      final attachmentIndex =
          b.attachments.build().indexWhere((a) => a.id == action.payload.id);
      b.attachments[attachmentIndex] = b.attachments[attachmentIndex].rebuild(
        (b) => b
          ..fileAvailable = action.payload.fileAvailable
          ..downloading = false,
      );
    },
  );
}

void _markAsRead(
    MessagesState state, Action<int> action, MessagesStateBuilder builder) {
  if (action.payload == state.showMessage) {
    builder.showMessage = null;
  }
  final index = state.messages.indexWhere((m) => m.id == action.payload);
  if (index == -1) {
    // This means that we are trying to mark a message as read that has not been loaded yet.
    // This happens when marking a message as read via a notification.
    return;
  }
  // Only a guess until the server confirms with its own timestamp; see
  // MessagesActionsNames.markedAsRead.
  builder.messages[index] = state.messages[index].rebuild(
    (b) => b..timeRead = now,
  );
}

/// Applies the timestamp the server reported, so the local state matches what
/// the next `getMyMessages` will return.
void _markedAsRead(MessagesState state, Action<MarkedAsReadPayload> action,
    MessagesStateBuilder builder) {
  final index = state.messages.indexWhere((m) => m.id == action.payload.id);
  if (index == -1) return;
  builder.messages[index] = state.messages[index].rebuild(
    (b) => b..timeRead = action.payload.timeRead,
  );
}

MessagesState _parseMessages(List json, MessagesState state) {
  final messages = parseEach<Message>(
      json,
      (dynamic m) =>
          tryParse(getMap(m), (Map? m) => _parseMessage(m!, state)));
  return MessagesState(
    (b) => b
      ..messages = ListBuilder<Message>(messages)
      ..lastFetched = UtcDateTime.now(),
  );
}

Message _parseMessage(Map json, MessagesState state) {
  final message = MessageBuilder()
    ..subject = getString(json["subject"])
    ..text = getString(json["text"])
    ..timeSent = UtcDateTime.parse(getString(json["timeSent"])!)
    ..timeRead = json["timeRead"] != null
        ? UtcDateTime.parse(getString(json["timeRead"])!)
        : null
    ..recipientString = tidyRecipientString(getString(json["recipientString"]))
    ..fromName = getString(json["fromName"])
    ..id = getInt(json["id"])
    ..toUserId = getInt(json["toUserId"]) ?? 0
    ..archived = (_flag(json["label_archived"]) ?? false) ||
        (_flag(json["archived"]) ?? false) ||
        (_flag(json["rarchived"]) ?? false)
    ..showReply = _flag(json["showReply"])
    ..needsResponse = _flag(json["needsResponse"])
    ..historyString = getString(json["historyString"])
    ..responseType = getString(json["responseType"])
    ..needsSignature = _flag(json["needsSignature"])
    // Older register versions send no labels: then the user's own messages
    // (toUserId 0) are the outgoing ones, everything else came in.
    ..outgoing =
        _flag(json["label_outgoing"]) ?? ((getInt(json["toUserId"]) ?? 0) <= 0)
    ..incoming = _flag(json["label_incoming"]) ??
        ((getInt(json["toUserId"]) ?? 0) > 0 &&
            !(_flag(json["label_archived"]) ?? false))
    ..archiveMessageEnabled = getInt(json["archiveMessageEnabled"]) ?? 0
    ..fromUserId = getInt(json["fromUserId"])
    ..responseRequired = getBool(json["responseRequired"]) ?? false
    ..response = getString(json["response"])
    ..signatureRequired = getBool(json["signatureRequired"]) ?? false
    ..responseSignature = getString(json["responseSignature"])
    ..needsParentSignature = getBool(json["needsParentSignature"]) ?? false;
  final oldMessage = state.messages.firstWhereOrNull(
    (m) => m.id == message.id,
  );
  final attachments = ListBuilder<MessageAttachmentFile>();
  for (final attachmentJson in getList(json["submissions"]) ?? <dynamic>[]) {
    final attachment = _parseAttachment(getMap(attachmentJson)!, oldMessage);
    if (attachment != null) {
      attachments.add(attachment);
    }
  }
  message.attachments = attachments;
  return message.build();
}

/// The register sends its labels as true/false, 1/0 or "1"/"0".
bool? _flag(dynamic value) {
  if (value == null) return null;
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) {
    if (value == "1" || value.toLowerCase() == "true") return true;
    if (value == "0" || value.toLowerCase() == "false" || value.isEmpty) {
      return false;
    }
  }
  return null;
}

MessageAttachmentFile? _parseAttachment(Map json, Message? oldMessage) {
  if (getString(json["type"]) != "file" ||
      getBool(json["isDownloadable"]) != true) {
    return null;
  }

  final id = getInt(json["id"]);
  final messageId = getInt(json["messageId"]);
  final originalName = getString(json["originalName"]);
  final file = getString(json["file"]);

  if ([id, messageId, originalName, file].contains(null)) {
    return null;
  }

  final oldAttachment = oldMessage?.attachments.firstWhereOrNull(
    (a) => a.id == id,
  );

  final attachment = MessageAttachmentFileBuilder()
    ..id = id
    ..messageId = messageId
    ..originalName = originalName
    ..file = file;
  if (oldAttachment?.file == file) {
    attachment.fileAvailable = oldAttachment!.fileAvailable;
  }
  return attachment.build();
}
