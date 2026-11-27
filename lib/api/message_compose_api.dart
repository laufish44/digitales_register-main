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

/// Writing a message, mirroring what the web app's compose dialog does.
///
/// The flow the server expects is three steps:
///  1. `getRecipients` turns a search string into *recipient groups*
///     (a class, a teacher, a parent group, ...), each identified by
///     `{id, type}`.
///  2. `getRecipientsDetails` expands the chosen groups into the individual
///     people, each with a `selected` and a `disabled` flag.
///  3. `sendMessage` takes that (possibly edited) structure back, plus the
///     message itself.
///
/// The groups and details are passed through untouched: the server invented
/// them and only it needs to understand every field. This app only reads the
/// few keys it has to display or toggle, which keeps it working even when the
/// server adds fields.
///
/// This is deliberately a plain service rather than redux state: the whole
/// flow is transient, lives only while the compose screen is open, and none of
/// it is worth persisting.
library;

import 'package:dr/i18n.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:developer';

import 'package:dr/middleware/middleware.dart';
import 'package:dr/util.dart';

/// A group of recipients as the server describes it.
class RecipientGroup {
  RecipientGroup(this.raw);

  final Map<dynamic, dynamic> raw;

  Object? get id => raw["id"];
  Object? get type => raw["type"];

  /// A human readable label. The server is not consistent about which key
  /// holds it, so the likely candidates are tried in turn.
  String get label {
    for (final key in const ["name", "title", "label", "fullName", "text"]) {
      final value = raw[key];
      if (value is String && value.trim().isNotEmpty) return value;
    }
    return id?.toString() ?? tr("Unbekannt");
  }

  /// An extra line of context, e.g. the class or the role.
  String? get sublabel {
    for (final key in const ["typeName", "description", "roleName", "info"]) {
      final value = raw[key];
      if (value is String && value.trim().isNotEmpty) return value;
    }
    return null;
  }

  bool sameAs(RecipientGroup other) => id == other.id && type == other.type;
}

/// One expanded group with the individual people in it.
class RecipientDetailGroup {
  RecipientDetailGroup(this.raw)
      : details = (getList(raw["details"]) ?? const [])
            .map((dynamic d) => RecipientDetail(getMap(d) ?? {}))
            .toList();

  final Map<dynamic, dynamic> raw;
  final List<RecipientDetail> details;

  String get label {
    for (final key in const ["name", "title", "label", "typeName"]) {
      final value = raw[key];
      if (value is String && value.trim().isNotEmpty) return value;
    }
    return tr("Empfänger");
  }

  /// The group, with the current selection written back into it.
  Map<dynamic, dynamic> toJson() => {
        ...raw,
        "details": details.map((d) => d.toJson()).toList(),
      };
}

class RecipientDetail {
  RecipientDetail(this.raw)
      : selected = raw["selected"] == true,
        disabled = raw["disabled"] == true;

  final Map<dynamic, dynamic> raw;
  bool selected;
  final bool disabled;

  String get label {
    for (final key in const ["name", "fullName", "title", "label"]) {
      final value = raw[key];
      if (value is String && value.trim().isNotEmpty) return value;
    }
    return raw["id"]?.toString() ?? tr("Unbekannt");
  }

  Map<dynamic, dynamic> toJson() => {...raw, "selected": selected};
}

/// A message type ("Mitteilung", "Entschuldigung", ...).
class MessageSendType {
  MessageSendType(this.raw);

  final Map<dynamic, dynamic> raw;

  Object? get typeId => raw["typeId"] ?? raw["id"];
  bool get signatureRequired => raw["signatureRequired"] == true;
  bool get responseRequired => raw["responseRequired"] == true;

  String get label {
    for (final key in const ["name", "title", "label", "typeName"]) {
      final value = raw[key];
      if (value is String && value.trim().isNotEmpty) return value;
    }
    return typeId?.toString() ?? tr("Standard");
  }
}

/// Who may see the message.
class MessagePermission {
  MessagePermission(this.raw);

  final Map<dynamic, dynamic> raw;

  Object? get id => raw["id"];

  String get label {
    for (final key in const ["name", "title", "label"]) {
      final value = raw[key];
      if (value is String && value.trim().isNotEmpty) return value;
    }
    return id?.toString() ?? tr("Standard");
  }
}

class MessageTypes {
  MessageTypes({required this.types, required this.permissions});

  final List<MessageSendType> types;
  final List<MessagePermission> permissions;
}

class MessageComposeApi {
  const MessageComposeApi();

  /// The available message types and visibility options.
  Future<MessageTypes?> loadTypes() async {
    final dynamic response = await sendApiRequest("api/message/getTypes");
    final map = getMap(response);
    if (map == null) return null;
    return MessageTypes(
      types: (getList(map["types"]) ?? const [])
          .map((dynamic t) => MessageSendType(getMap(t) ?? {}))
          .toList(),
      permissions: (getList(map["permissions"]) ?? const [])
          .map((dynamic p) => MessagePermission(getMap(p) ?? {}))
          .toList(),
    );
  }

  /// Turns user ids into recipient groups, used when replying.
  ///
  /// The web app calls this with the sender of the message being answered.
  Future<List<RecipientGroup>> initialRecipients(List<int> userIds) async {
    if (userIds.isEmpty) return const [];
    final dynamic response = await sendApiRequest(
      "api/message/getInitialRecipients",
      args: {"initialRecipientIds": userIds},
    );
    return (getList(response) ?? const [])
        .map((dynamic r) => RecipientGroup(getMap(r) ?? {}))
        .toList();
  }

  /// Searches for recipients. The web app only queries from two characters on.
  Future<List<RecipientGroup>> searchRecipients(String filter) async {
    if (filter.trim().length < 2) return const [];
    final dynamic response = await sendApiRequest(
      "api/message/getRecipients",
      args: {"filter": filter},
    );
    return (getList(response) ?? const [])
        .map((dynamic r) => RecipientGroup(getMap(r) ?? {}))
        .toList();
  }

  /// Expands the chosen groups into individual recipients.
  Future<({int total, List<RecipientDetailGroup> groups})?> loadDetails(
    List<RecipientGroup> groups,
  ) async {
    final dynamic response = await sendApiRequest(
      "api/message/getRecipientsDetails",
      args: {"recipientGroups": groups.map((g) => g.raw).toList()},
    );
    final map = getMap(response);
    if (map == null) return null;
    return (
      total: getInt(map["recipientsNumber"]) ?? 0,
      groups: (getList(map["recipientsDetails"]) ?? const [])
          .map((dynamic d) => RecipientDetailGroup(getMap(d) ?? {}))
          .toList(),
    );
  }

  /// Uploads a file as an attachment of the message being written, as the
  /// web app does before sending. Returns the attachment, or a reason why not.
  Future<({MessageAttachmentDraft? attachment, String? error})>
      uploadAttachment(File file) async {
    final name = file.uri.pathSegments.last;
    final dynamic response = await uploadApiFile(
      "api/message/messageSubmissionUpload",
      file,
      fields: {"title": "", "categoryId": 0},
      fileName: name,
    );
    final map = getMap(response);
    if (map == null)
      return (attachment: null, error: tr("Keine Antwort vom Server"));
    if (map["error"] != null) {
      return (
        attachment: null,
        error: getString(map["message"]) ?? tr("Hochladen abgelehnt"),
      );
    }
    final id = getInt(map["submissionId"]);
    if (id == null || id == 0) {
      return (attachment: null, error: tr("Hochladen fehlgeschlagen"));
    }
    return (
      attachment: MessageAttachmentDraft.uploaded(
        submissionId: id,
        name: getString(map["originalName"]) ?? name,
      ),
      error: null,
    );
  }

  /// Sends the message. Returns null on success, or a message to show.
  ///
  /// [quote] is a Quill delta (its `ops`) put below the text in italics — the
  /// message answered or forwarded, as e-mail programs do.
  Future<String?> send({
    required List<RecipientDetailGroup> recipients,
    required String subject,
    required String text,
    required MessageSendType type,
    required MessagePermission permission,
    List<MessageAttachmentDraft> attachments = const [],
    String? quoteTitle,
    List<dynamic>? quote,
  }) async {
    final dynamic response = await sendApiRequest(
      "api/message/sendMessage",
      args: {
        "recipientsDetails": recipients.map((r) => r.toJson()).toList(),
        "message": <String, Object?>{
          "subject": subject,
          // The web app stores the body as a Quill delta, and the message list
          // renders it as one, so a plain paragraph has to be wrapped as well.
          "text": json.encode({
            "ops": messageOps(text, quoteTitle: quoteTitle, quote: quote),
          }),
          "signatureRequired": type.signatureRequired,
          "responseRequired": type.responseRequired,
          "responseType": type.typeId,
          "permission": permission.id,
          "submissions": [for (final a in attachments) a.toJson()],
        },
      },
    );
    final map = getMap(response);
    if (map == null) return tr("Keine Antwort vom Server");
    if (map["success"] == true) return null;
    final error = getString(map["error"]);
    log("sendMessage failed: $error");
    return error == null
        ? tr("Die Mitteilung konnte nicht gesendet werden")
        : tr("Die Mitteilung wurde abgelehnt ({0})", [error]);
  }
}

/// The Quill delta of a message: [text], and below it — after an empty line —
/// [quoteTitle] and the [quote] in italics.
List<Map<String, Object?>> messageOps(
  String text, {
  String? quoteTitle,
  List<dynamic>? quote,
}) {
  final ops = <Map<String, Object?>>[
    {"insert": text.endsWith("\n") ? text : "$text\n"},
  ];
  if (quote == null || quote.isEmpty) return ops;
  ops.add({"insert": "\n"});
  if (quoteTitle != null) {
    ops
      ..add({
        "insert": quoteTitle,
        "attributes": {"italic": true},
      })
      ..add({"insert": "\n\n"});
  }
  for (final raw in quote) {
    final op = getMap(raw);
    final insert = op?["insert"];
    if (insert is! String) continue;
    final attributes =
        Map<String, Object?>.from(getMap(op?["attributes"]) ?? {});
    attributes["italic"] = true;
    ops.add({"insert": insert, "attributes": attributes});
  }
  final last = ops.last["insert"]! as String;
  if (!last.endsWith("\n")) ops.add({"insert": "\n"});
  return ops;
}

/// An attachment of a message being written: a file uploaded for it, or one
/// carried over from the message being forwarded.
class MessageAttachmentDraft {
  const MessageAttachmentDraft.uploaded({
    required int this.submissionId,
    required this.name,
  })  : sourceMessageId = null,
        sourceSubmissionId = null;

  const MessageAttachmentDraft.forwarded({
    required int this.sourceMessageId,
    required int this.sourceSubmissionId,
    required this.name,
  }) : submissionId = null;

  final int? submissionId;
  final int? sourceMessageId, sourceSubmissionId;
  final String name;

  bool get isForwarded => sourceMessageId != null;

  /// As the web app sends it.
  Map<String, Object?> toJson() => isForwarded
      ? {
          "kind": "forwarded",
          "sourceMessageId": sourceMessageId,
          "sourceSubmissionId": sourceSubmissionId,
        }
      : {"kind": "temporary", "submissionId": submissionId};
}
