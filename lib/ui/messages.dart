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
import 'dart:convert';

import 'package:badges/badges.dart' as badge;
import 'package:dr/ui/current_lesson.dart';
import 'package:dr/app_state.dart';
import 'package:dr/data.dart';
import 'package:dr/ui/animated_linear_progress_indicator.dart';
import 'package:dr/ui/attachment_actions.dart';
import 'package:dr/ui/last_fetched_overlay.dart';
import 'package:dr/ui/message_compose.dart';
import 'package:dr/ui/no_internet.dart';
import 'package:dr/util.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:quill_delta/quill_delta.dart';
import 'package:quill_delta_viewer/quill_delta_viewer.dart';
import 'package:responsive_scaffold/responsive_scaffold.dart';
import 'package:share_plus/share_plus.dart';

class MessagesPage extends StatelessWidget {
  final MessagesState? state;
  final bool noInternet;
  final bool composeEnabled;
  final void Function(MessageAttachmentFile message) onOpenFile;
  final void Function(MessageAttachmentFile message) onSaveFileAs;
  final void Function(MessageAttachmentFile message) onCopyFile;
  final void Function(Message message) onMarkAsRead;
  final void Function(Message message) onArchive;
  final void Function(Message message, String? response, String? signature)
      onReply;
  final VoidCallback onMessageSent;

  const MessagesPage({
    super.key,
    required this.state,
    required this.noInternet,
    required this.composeEnabled,
    required this.onOpenFile,
    required this.onSaveFileAs,
    required this.onCopyFile,
    required this.onMarkAsRead,
    required this.onArchive,
    required this.onReply,
    required this.onMessageSent,
  });

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: MessageFolder.values.length,
      child: Scaffold(
        appBar: ResponsiveAppBar(
          title: PageTitle(tr("Mitteilungen")),
        ),
        floatingActionButton: composeEnabled
            ? FloatingActionButton.extended(
                onPressed: () async {
                  if (await showComposeMessage(context)) onMessageSent();
                },
                icon: const Icon(Icons.edit),
                label: Text(tr("Schreiben")),
              )
            : null,
        body: state == null
            ? noInternet
                ? const NoInternet()
                : const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  // In the body rather than the app bar: ResponsiveAppBar has
                  // no `bottom`, and the page should not grow a second bar.
                  Material(
                    color: Theme.of(context).colorScheme.surface,
                    child: TabBar(
                      isScrollable: true,
                      tabAlignment: TabAlignment.start,
                      labelColor: Theme.of(context).colorScheme.secondary,
                      unselectedLabelColor:
                          Theme.of(context).textTheme.bodyMedium?.color,
                      tabs: [
                        for (final folder in MessageFolder.values)
                          Tab(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(folder.icon, size: 18),
                                const SizedBox(width: 6),
                                Text(_tabLabel(folder)),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: LastFetchedOverlay(
                      lastFetched: state!.lastFetched,
                      noInternet: noInternet,
                      child: Stack(
                        children: <Widget>[
                          AnimatedLinearProgressIndicator(
                            show: state!.showMessage != null &&
                                !state!.messages
                                    .any((m) => m.id == state!.showMessage),
                          ),
                          TabBarView(
                            children: [
                              for (final folder in MessageFolder.values)
                                _folderList(context, folder),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  String _tabLabel(MessageFolder folder) {
    final unread = state!.messages.where(folder.contains).where((m) => m.isNew);
    return unread.isEmpty ? folder.label : "${folder.label} (${unread.length})";
  }

  Widget _folderList(BuildContext context, MessageFolder folder) {
    final messages = state!.messages.where(folder.contains).toList();
    if (messages.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            folder.emptyText,
            style: Theme.of(context).textTheme.headlineSmall,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return ListView.builder(
      // Room for the floating button over the last message.
      padding: const EdgeInsets.only(bottom: 80),
      itemCount: messages.length,
      itemBuilder: (context, i) {
        return MessageWidget(
          key: ValueKey(messages[i].id),
          message: messages[i],
          onOpenFile: onOpenFile,
          onSaveFileAs: onSaveFileAs,
          onCopyFile: onCopyFile,
          onMarkAsRead: onMarkAsRead,
          onArchive: onArchive,
          onReply: onReply,
          noInternet: noInternet,
          expand: messages[i].id == state!.showMessage,
          composeEnabled: composeEnabled,
          onMessageSent: onMessageSent,
        );
      },
    );
  }
}

/// The tabs of the messages page (#37), as on the register's website.
enum MessageFolder {
  all,
  received,
  sent,
  archived;

  String get label => switch (this) {
        all => tr("Alle"),
        received => tr("Empfangen"),
        sent => tr("Gesendet"),
        archived => tr("Archiviert"),
      };

  IconData get icon => switch (this) {
        all => Icons.all_inbox_outlined,
        received => Icons.move_to_inbox_outlined,
        sent => Icons.outbox_outlined,
        archived => Icons.archive_outlined,
      };

  String get emptyText => switch (this) {
        all => tr("Noch keine Mitteilungen"),
        received => tr("Keine empfangenen Mitteilungen"),
        sent => tr("Du hast noch keine Mitteilungen geschrieben"),
        archived => tr("Nichts im Archiv"),
      };

  /// "Alle" leaves the archive out, like the website does: archiving is how
  /// one gets a message out of the way.
  bool contains(Message m) => switch (this) {
        all => !m.archived,
        received => !m.archived && m.incoming,
        sent => !m.archived && m.outgoing,
        archived => m.archived,
      };
}

class MessageWidget extends StatefulWidget {
  final Message message;
  final void Function(MessageAttachmentFile message) onOpenFile;
  final void Function(MessageAttachmentFile message) onSaveFileAs;
  final void Function(MessageAttachmentFile message) onCopyFile;
  final void Function(Message message) onMarkAsRead;
  final void Function(Message message)? onArchive;
  final void Function(Message message, String? response, String? signature)?
      onReply;
  final bool noInternet;
  final bool expand;

  /// Whether replying and forwarding are offered.
  final bool composeEnabled;
  final VoidCallback onMessageSent;

  const MessageWidget({
    super.key,
    required this.message,
    required this.onOpenFile,
    required this.onSaveFileAs,
    required this.onCopyFile,
    required this.noInternet,
    required this.onMarkAsRead,
    this.onArchive,
    this.onReply,
    required this.expand,
    required this.composeEnabled,
    required this.onMessageSent,
  });

  @override
  _MessageWidgetState createState() => _MessageWidgetState();
}

class _MessageWidgetState extends State<MessageWidget> {
  late final bool initiallyExpanded;
  final _signature = TextEditingController();
  var _signatureMissing = false;
  final _expansion = ExpansionTileController();

  @override
  void initState() {
    initiallyExpanded = widget.expand;
    super.initState();
  }

  @override
  void dispose() {
    _signature.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (initiallyExpanded) {
      widget.onMarkAsRead(widget.message);
    }
    final textTheme = Theme.of(context).textTheme;
    // #40: on Android only the arrow opened a message. Subject, sender and
    // date are one tap target of their own now, over the whole header.
    void toggle() => _expansion.isExpanded
        ? _expansion.collapse()
        : _expansion.expand();
    return ExpansionTile(
      controller: _expansion,
      initiallyExpanded: initiallyExpanded,
      onExpansionChanged: (expanded) {
        if (expanded && widget.message.isNew) {
          widget.onMarkAsRead(widget.message);
        }
      },
      title: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: toggle,
        child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.message.subject,
                  style: textTheme.titleMedium,
                ),
                Text(
                  "${widget.message.fromName} · "
                  "${DateFormat("d.M.yy", dateLocale).format(widget.message.timeSent)}",
                  style: textTheme.bodySmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          // Only the message's own state decides this. It used to also show
          // for whatever message was opened from a notification, which marked
          // an already read message as new.
          if (widget.message.isNew)
            badge.Badge(
              badgeStyle: badge.BadgeStyle(
                shape: badge.BadgeShape.square,
                borderRadius: BorderRadius.circular(20),
                badgeColor: widget.message.needsAction
                    ? Colors.orange
                    : Theme.of(context).colorScheme.error,
              ),
              badgeContent: Text(
                // A message that was opened but still waits for an answer or a
                // signature stays flagged - saying "neu" would be misleading.
                widget.message.needsAction ? tr("offen") : tr("neu"),
                style: const TextStyle(color: Colors.white),
              ),
            )
        ],
        ),
      ),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 16,
          ).copyWith(
            bottom: 8,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header and text can be selected and copied (#13); the
              // buttons below stay plain buttons.
              SelectionArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // One text with line breaks, so copying the lines keeps
                    // them apart (#20).
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: tr("Gesendet: "),
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          TextSpan(
                              text:
                                  "${DateFormat("d.M.yy H:mm").format(widget.message.timeSent)}\n"),
                          TextSpan(
                            text: tr("Von: "),
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          TextSpan(text: "${widget.message.fromName}\n"),
                          TextSpan(
                            text: tr("An: "),
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          TextSpan(text: widget.message.recipientString)
                        ],
                      ),
                    ),
                    if (widget.message.historyString?.isNotEmpty ?? false)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          widget.message.historyString!,
                          style: const TextStyle(fontStyle: FontStyle.italic),
                        ),
                      ),
                    if (widget.message.needsAction && !widget.message.canReply)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Row(
                          children: [
                            const Icon(Icons.pending_actions,
                                size: 18, color: Colors.orange),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                widget.message.needsParentSignature
                                    ? tr(
                                        "Diese Mitteilung kann nur von einem "
                                        "Erziehungsberechtigten bestätigt werden.")
                                    : widget.message.responseRequired &&
                                            widget.message.response == null
                                        ? tr(
                                            "Diese Mitteilung erwartet eine Antwort. "
                                            "Bitte über die Website beantworten.")
                                        : tr(
                                            "Diese Mitteilung muss noch unterschrieben "
                                            "werden. Bitte über die Website erledigen."),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                          ],
                        ),
                      ),
                    const Divider(),
                    renderMessage(widget.message.text, context),
                  ],
                ),
              ),
              if (widget.message.attachments.isNotEmpty) ...[
                const Divider(),
                Text(
                  widget.message.attachments.length > 1
                      ? tr("Anhänge:")
                      : tr("Anhang:"),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ],
              ...[
                for (final attachment in widget.message.attachments)
                  [
                    AttachmentActions(
                      name: attachment.originalName,
                      // Without the file cached there is nothing to open, save
                      // or copy until it can be fetched.
                      enabled: attachment.fileAvailable || !widget.noInternet,
                      onOpen: () => widget.onOpenFile(attachment),
                      onSaveAs: () => widget.onSaveFileAs(attachment),
                      onCopy: () => widget.onCopyFile(attachment),
                    ),
                    AnimatedLinearProgressIndicator(
                      show: attachment.downloading,
                    ),
                  ]
              ].intersperse(const Divider()),
              if (widget.message.canReply && widget.onReply != null) ...[
                const Divider(),
                Text(
                  widget.message.awaitsSignature
                      ? tr("Diese Mitteilung muss unterschrieben werden:")
                      : tr("Diese Mitteilung erwartet eine Antwort:"),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 6),
                // The website's signature box (#39): first and last name,
                // at most 128 characters.
                if (widget.message.awaitsSignature)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: TextField(
                      controller: _signature,
                      maxLength: 128,
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(
                        labelText: tr("Vor- und Nachname"),
                        helperText: tr(
                            "Bitte bestätige mit deinem Vor- und Nachnamen"),
                        errorText: _signatureMissing
                            ? tr("Bitte gib deinen Vor- und Nachnamen ein")
                            : null,
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (_) {
                        if (_signatureMissing) {
                          setState(() => _signatureMissing = false);
                        }
                      },
                    ),
                  ),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    if (widget.message.asksForAgreement) ...[
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                            backgroundColor: Colors.green.shade700),
                        onPressed: _busy ? null : () => _answer("agree"),
                        icon: const Icon(Icons.check),
                        label: Text(tr("Stimme zu")),
                      ),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                            backgroundColor:
                                Theme.of(context).colorScheme.error),
                        onPressed: _busy ? null : () => _answer("not_agree"),
                        icon: const Icon(Icons.close),
                        label: Text(tr("Stimme nicht zu")),
                      ),
                    ] else
                      FilledButton.icon(
                        onPressed: _busy ? null : () => _answer(null),
                        icon: const Icon(Icons.draw_outlined),
                        label: Text(tr("Bestätigen")),
                      ),
                  ],
                ),
              ],
              const Divider(),
              Wrap(
                spacing: 8,
                children: [
                  if (widget.composeEnabled &&
                      widget.message.fromUserId != null &&
                      !widget.message.outgoing)
                    TextButton.icon(
                      onPressed: () => _compose(ComposeMode.reply),
                      icon: const Icon(Icons.reply, size: 20),
                      label: Text(tr("Antworten")),
                    ),
                  if (widget.composeEnabled)
                    TextButton.icon(
                      onPressed: () => _compose(ComposeMode.forward),
                      icon: const Icon(Icons.forward, size: 20),
                      label: Text(tr("Weiterleiten")),
                    ),
                  TextButton.icon(
                    onPressed: _share,
                    icon: const Icon(Icons.ios_share, size: 20),
                    label: Text(tr("Teilen / Drucken")),
                  ),
                  if (widget.onArchive != null &&
                      (widget.message.canArchive ||
                          widget.message.canUnarchive))
                    TextButton.icon(
                      onPressed: widget.noInternet || widget.message.archiving
                          ? null
                          : () => widget.onArchive!(widget.message),
                      icon: Icon(
                        widget.message.archived
                            ? Icons.unarchive_outlined
                            : Icons.archive_outlined,
                        size: 20,
                      ),
                      label: Text(widget.message.archived
                          ? tr("Wiederherstellen")
                          : tr("Archivieren")),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  bool get _busy => widget.noInternet || widget.message.replying;

  /// [response] is `agree`, `not_agree` or null for "Bestätigen"; the name
  /// goes along where a signature is asked for.
  void _answer(String? response) {
    String? signature;
    if (widget.message.awaitsSignature) {
      signature = _signature.text.trim();
      if (signature.isEmpty) {
        setState(() => _signatureMissing = true);
        return;
      }
    }
    widget.onReply!(widget.message, response, signature);
  }

  Future<void> _compose(ComposeMode mode) async {
    if (await showComposeMessage(context, mode: mode, source: widget.message)) {
      widget.onMessageSent();
    }
  }

  /// Hands the message to the system's share sheet, from where it can also be
  /// printed or saved as a PDF.
  Future<void> _share() async {
    final body = StringBuffer()
      ..writeln(widget.message.subject)
      ..writeln()
      ..writeln(tr("Von: {0}", [widget.message.fromName]))
      ..writeln(tr("An: {0}", [widget.message.recipientString]))
      ..writeln(tr("Gesendet: {0}",
          [DateFormat("d.M.yy H:mm").format(widget.message.timeSent)]))
      ..writeln()
      ..writeln(plainTextOfMessage(widget.message.text));
    await shareText(
      text: body.toString(),
      subject: widget.message.subject,
      context: context,
    );
  }
}

Widget renderMessage(String msg, BuildContext context) {
  return QuillDeltaViewer(
      delta: Delta.fromJson(jsonDecode(msg)["ops"] as List));
}

/// Opens the system share sheet, which is also the route to printing and to
/// saving as a PDF on both Windows and Android.
Future<void> shareText({
  required String text,
  required String subject,
  required BuildContext context,
}) async {
  // iPads position the share sheet relative to the widget that opened it.
  final box = context.findRenderObject() as RenderBox?;
  await Share.share(
    text,
    subject: subject,
    sharePositionOrigin:
        box == null ? null : box.localToGlobal(Offset.zero) & box.size,
  );
}

/// The message body as plain text, for quoting, sharing and printing.
///
/// Messages are stored as Quill deltas; anything that is not a plain string
/// insert (an image, say) is skipped rather than shown as raw json.
String plainTextOfMessage(String msg) {
  try {
    final buffer = StringBuffer();
    for (final op in Delta.fromJson(jsonDecode(msg)["ops"] as List).toList()) {
      final data = op.data;
      if (data is String) buffer.write(data);
    }
    return buffer.toString().trim();
  } catch (_) {
    return "";
  }
}
