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

import 'package:built_redux/built_redux.dart';
import 'package:built_value/built_value.dart';

import 'package:dr/data.dart';
import 'package:dr/utc_date_time.dart';

part 'messages_actions.g.dart';

abstract class MessagesActions extends ReduxActions {
  factory MessagesActions() => _$MessagesActions();
  MessagesActions._();

  abstract final VoidActionDispatcher load;
  abstract final ActionDispatcher<List> loaded;
  abstract final ActionDispatcher<MessageAttachmentFile> downloadFile;
  abstract final ActionDispatcher<MessageAttachmentFile> fileAvailable;
  abstract final ActionDispatcher<MessageAttachmentFile> openFile;

  /// Downloads the attachment if needed, then asks where to put a copy.
  abstract final ActionDispatcher<MessageAttachmentFile> saveFileAs;

  /// Downloads the attachment if needed, then puts it on the clipboard.
  abstract final ActionDispatcher<MessageAttachmentFile> copyFile;

  abstract final ActionDispatcher<int> markAsRead;

  /// Carries the timestamp the server assigned when marking a message as read.
  abstract final ActionDispatcher<MarkedAsReadPayload> markedAsRead;

  /// Moves the message with this id into the archive, or out of it when it is
  /// archived already (#37).
  abstract final ActionDispatcher<int> archiveMessage;
  abstract final ActionDispatcher<ArchiveMessageResult> archivedMessage;
  abstract final ActionDispatcher<int> archiveMessageFailed;

  /// "Stimme zu" (`agree`) or "Stimme nicht zu" (`not_agree`).
  abstract final ActionDispatcher<ReplyPayload> reply;
  abstract final ActionDispatcher<ReplyPayload> replyDone;
}

class ReplyPayload {
  const ReplyPayload({
    required this.messageId,
    this.response,
    this.signature,
    this.accepted = false,
  });

  final int messageId;

  /// `agree` or `not_agree`; null for a message that is only confirmed.
  final String? response;

  /// First and last name, for a message that has to be signed (#39).
  final String? signature;

  /// Set on [MessagesActions.replyDone]: the register took the answer.
  final bool accepted;
}

class ArchiveMessageResult {
  const ArchiveMessageResult({required this.messageId, required this.archived});

  final int messageId;
  final bool archived;
}

abstract class MarkedAsReadPayload
    implements Built<MarkedAsReadPayload, MarkedAsReadPayloadBuilder> {
  factory MarkedAsReadPayload(
          [void Function(MarkedAsReadPayloadBuilder)? updates]) =
      _$MarkedAsReadPayload;
  MarkedAsReadPayload._();

  int get id;
  UtcDateTime? get timeRead;
}
