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

/// The screen for writing a new message.
///
/// Recipients are picked in two steps, exactly as on the website: first the
/// groups (a class, a teacher), then the individual people within them.
library;

import 'package:dr/i18n.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dr/api/message_compose_api.dart';
import 'package:dr/data.dart';
import 'package:dr/ui/messages.dart' show plainTextOfMessage;
import 'package:dr/util.dart' show getList, getMap;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How the compose screen was opened.
enum ComposeMode { newMessage, reply, forward }

/// Opens the compose screen. Returns true if a message was sent.
///
/// For [ComposeMode.reply] the sender of [source] is preselected as recipient;
/// for [ComposeMode.forward] the subject and body are carried over and the
/// recipients are left empty.
Future<bool> showComposeMessage(
  BuildContext context, {
  ComposeMode mode = ComposeMode.newMessage,
  Message? source,
}) async {
  final sent = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => MessageComposePage(mode: mode, source: source),
    ),
  );
  return sent ?? false;
}

class MessageComposePage extends StatefulWidget {
  const MessageComposePage({
    super.key,
    this.api = const MessageComposeApi(),
    this.mode = ComposeMode.newMessage,
    this.source,
  });

  final MessageComposeApi api;
  final ComposeMode mode;
  final Message? source;

  @override
  State<MessageComposePage> createState() => _MessageComposePageState();
}

class _MessageComposePageState extends State<MessageComposePage> {
  final searchController = TextEditingController();
  final subjectController = TextEditingController();
  final textController = TextEditingController();

  final selectedGroups = <RecipientGroup>[];
  List<RecipientGroup> searchResults = const [];
  List<RecipientDetailGroup> detailGroups = const [];

  MessageTypes? types;
  MessageSendType? selectedType;
  MessagePermission? selectedPermission;

  Timer? searchDebounce;
  bool searching = false;
  bool loadingDetails = false;
  bool sending = false;
  int step = 0;
  String? error;

  /// Files to send along: uploaded ones and, when forwarding, those of the
  /// original message — as the website does (#24).
  final attachments = <MessageAttachmentDraft>[];
  bool uploading = false;

  /// Whether the answered or forwarded message goes below the text, in
  /// italics, as in an e-mail (#24).
  bool includeQuote = true;

  /// Set when a saved draft was put back, for the banner offering to throw it
  /// away.
  bool draftRestored = false;
  Timer? draftDebounce;
  bool sent = false;

  String get _draftKey => switch (widget.mode) {
        ComposeMode.newMessage => "new",
        ComposeMode.reply => "reply_${widget.source?.id}",
        ComposeMode.forward => "forward_${widget.source?.id}",
      };

  @override
  void initState() {
    super.initState();
    unawaited(_loadTypes());
    _prefillFromSource();
    unawaited(_restoreDraft());
    subjectController.addListener(_scheduleDraftSave);
    textController.addListener(_scheduleDraftSave);
  }

  Future<void> _restoreDraft() async {
    final draft = await MessageDrafts.load(_draftKey);
    if (draft == null || !mounted) return;
    setState(() {
      if (draft.subject.isNotEmpty) subjectController.text = draft.subject;
      textController.text = draft.text;
      for (final raw in draft.groups) {
        final group = RecipientGroup(raw);
        if (!selectedGroups.any((g) => g.sameAs(group))) {
          selectedGroups.add(group);
        }
      }
      draftRestored = true;
    });
  }

  void _scheduleDraftSave() {
    draftDebounce?.cancel();
    draftDebounce = Timer(const Duration(milliseconds: 600), _saveDraft);
  }

  Future<void> _saveDraft() async {
    if (sent) return;
    await MessageDrafts.save(
      _draftKey,
      MessageDraft(
        subject: subjectController.text,
        text: textController.text,
        groups: [for (final g in selectedGroups) g.raw],
      ),
    );
  }

  Future<void> _discardDraft() async {
    await MessageDrafts.delete(_draftKey);
    if (!mounted) return;
    setState(() {
      draftRestored = false;
      textController.clear();
      if (widget.source == null) {
        subjectController.clear();
        selectedGroups.clear();
      } else {
        _prefillFromSource();
      }
    });
  }

  /// Carries subject, body and recipients over when replying or forwarding.
  void _prefillFromSource() {
    final source = widget.source;
    if (source == null) return;

    final prefix = widget.mode == ComposeMode.reply ? "AW: " : "WG: ";
    final subject = source.subject;
    subjectController.text =
        subject.toLowerCase().startsWith(prefix.toLowerCase())
            ? subject
            : "$prefix$subject";

    if (widget.mode == ComposeMode.forward) {
      // The original's text goes below as a quote when sending (see
      // _quoteOps); its files come along, as on the website.
      attachments.addAll([
        for (final file in source.attachments)
          MessageAttachmentDraft.forwarded(
            sourceMessageId: source.id,
            sourceSubmissionId: file.id,
            name: file.originalName,
          ),
      ]);
    }

    if (widget.mode == ComposeMode.reply && source.fromUserId != null) {
      unawaited(_prefillRecipient(source.fromUserId!));
    }
  }

  Future<void> _prefillRecipient(int userId) async {
    final groups = await widget.api.initialRecipients([userId]);
    if (!mounted || groups.isEmpty) return;
    setState(() => selectedGroups.addAll(groups));
    // The recipients are known, so go straight to writing.
    await _goToStep2();
  }

  @override
  void dispose() {
    draftDebounce?.cancel();
    // Whatever was typed last, also when the window is simply closed.
    if (!sent) unawaited(_saveDraft());
    searchDebounce?.cancel();
    searchController.dispose();
    subjectController.dispose();
    textController.dispose();
    super.dispose();
  }

  Future<void> _loadTypes() async {
    final loaded = await widget.api.loadTypes();
    if (!mounted) return;
    setState(() {
      types = loaded;
      selectedType =
          loaded?.types.isNotEmpty ?? false ? loaded!.types.first : null;
      selectedPermission = loaded?.permissions.isNotEmpty ?? false
          ? loaded!.permissions.first
          : null;
    });
  }

  void _onSearchChanged(String value) {
    searchDebounce?.cancel();
    if (value.trim().length < 2) {
      setState(() => searchResults = const []);
      return;
    }
    searchDebounce = Timer(const Duration(milliseconds: 350), () async {
      setState(() => searching = true);
      final results = await widget.api.searchRecipients(value);
      if (!mounted) return;
      setState(() {
        searching = false;
        searchResults = results
            .where((r) => !selectedGroups.any((s) => s.sameAs(r)))
            .toList();
      });
    });
  }

  Future<void> _goToStep2() async {
    setState(() {
      loadingDetails = true;
      error = null;
    });
    final details = await widget.api.loadDetails(selectedGroups);
    if (!mounted) return;
    setState(() {
      loadingDetails = false;
      if (details == null) {
        error = tr("Die Empfänger konnten nicht geladen werden");
      } else {
        detailGroups = details.groups;
        step = 1;
      }
    });
  }

  int get _selectedRecipientCount => detailGroups.fold(
        0,
        (sum, g) => sum + g.details.where((d) => d.selected).length,
      );

  bool get _canSend =>
      subjectController.text.trim().isNotEmpty &&
      textController.text.trim().isNotEmpty &&
      _selectedRecipientCount > 0 &&
      selectedType != null &&
      selectedPermission != null &&
      !sending;

  String get _quoteTitle => widget.mode == ComposeMode.forward
      ? tr("Weitergeleitete Mitteilung:")
      : tr("Antwort auf die Mitteilung:");

  /// The original message as Quill operations, or null when it is not to be
  /// quoted.
  List<dynamic>? get _quote {
    final source = widget.source;
    if (source == null || !includeQuote) return null;
    try {
      return getList(getMap(jsonDecode(source.text))?["ops"]);
    } catch (_) {
      return [
        {"insert": "${plainTextOfMessage(source.text)}\n"}
      ];
    }
  }

  Future<void> _addFiles() async {
    final picked = await FilePicker.pickFiles(allowMultiple: true);
    if (picked == null || !mounted) return;
    setState(() {
      uploading = true;
      error = null;
    });
    for (final file in picked.files) {
      final path = file.path;
      if (path == null) continue;
      final result = await widget.api.uploadAttachment(File(path));
      if (!mounted) return;
      setState(() {
        if (result.attachment != null) {
          attachments.add(result.attachment!);
        } else {
          error = "${file.name}: ${result.error}";
        }
      });
    }
    if (mounted) setState(() => uploading = false);
  }

  Widget _attachmentSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final a in attachments)
              InputChip(
                avatar: Icon(a.isForwarded ? Icons.forward : Icons.attach_file,
                    size: 18),
                label: Text(a.name),
                onDeleted: () => setState(() => attachments.remove(a)),
              ),
          ],
        ),
        TextButton.icon(
          onPressed: uploading || sending ? null : _addFiles,
          icon: uploading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.attach_file),
          label:
              Text(uploading ? tr("Wird hochgeladen …") : tr("Datei anhängen")),
        ),
        if (widget.source != null && widget.mode != ComposeMode.newMessage)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(widget.mode == ComposeMode.forward
                ? tr("Ursprüngliche Mitteilung unten anfügen")
                : tr("Mitteilung, auf die du antwortest, unten anfügen")),
            subtitle: includeQuote
                ? Text(
                    "$_quoteTitle ${plainTextOfMessage(widget.source!.text)}",
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontStyle: FontStyle.italic),
                  )
                : null,
            value: includeQuote,
            onChanged: (value) => setState(() => includeQuote = value),
          ),
      ],
    );
  }

  Future<void> _send() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr("Mitteilung senden?")),
        content: Text(
          tr(
              "Die Mitteilung geht an {0} "
              "{1} "
              "und kann nicht zurückgenommen werden.",
              [
                _selectedRecipientCount,
                _selectedRecipientCount == 1 ? tr("Person") : tr("Personen")
              ]),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr("Abbrechen")),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr("Senden")),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      sending = true;
      error = null;
    });
    final failure = await widget.api.send(
      recipients: detailGroups,
      subject: subjectController.text.trim(),
      text: textController.text.trim(),
      type: selectedType!,
      permission: selectedPermission!,
      attachments: attachments,
      quoteTitle: _quote == null ? null : _quoteTitle,
      quote: _quote,
    );
    if (!mounted) return;
    setState(() => sending = false);
    if (failure == null) {
      sent = true;
      draftDebounce?.cancel();
      await MessageDrafts.delete(_draftKey);
      if (!mounted) return;
      Navigator.pop(context, true);
    } else {
      setState(() => error = failure);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          step == 0
              ? tr("Empfänger wählen")
              : switch (widget.mode) {
                  ComposeMode.reply => tr("Antworten"),
                  ComposeMode.forward => tr("Weiterleiten"),
                  ComposeMode.newMessage => tr("Neue Mitteilung"),
                },
        ),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => step == 1
              ? setState(() => step = 0)
              : Navigator.pop(context, false),
        ),
      ),
      body: Column(
        children: [
          if (draftRestored)
            MaterialBanner(
              leading: const Icon(Icons.drafts_outlined),
              content: Text(tr("Dein Entwurf von zuletzt ist wieder da.")),
              actions: [
                TextButton(
                  onPressed: _discardDraft,
                  child: Text(tr("Verwerfen")),
                ),
                TextButton(
                  onPressed: () => setState(() => draftRestored = false),
                  child: Text(tr("OK")),
                ),
              ],
            ),
          if (error != null)
            MaterialBanner(
              backgroundColor: Theme.of(context).colorScheme.errorContainer,
              content: Text(error!),
              actions: [
                TextButton(
                  onPressed: () => setState(() => error = null),
                  child: Text(tr("OK")),
                ),
              ],
            ),
          // Keyed, so the fields keep their state and focus when the error
          // banner above comes or goes.
          Expanded(
            key: const ValueKey("compose"),
            child: step == 0 ? _buildStep1() : _buildStep2(),
          ),
        ],
      ),
      floatingActionButton: step == 0
          ? FloatingActionButton.extended(
              onPressed:
                  selectedGroups.isEmpty || loadingDetails ? null : _goToStep2,
              icon: loadingDetails
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.arrow_forward),
              label: Text(tr("Weiter")),
            )
          : ListenableBuilder(
              listenable: Listenable.merge([subjectController, textController]),
              builder: (context, _) => FloatingActionButton.extended(
                onPressed: _canSend ? _send : null,
                icon: sending
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.send),
                label: Text(tr("Senden")),
              ),
            ),
    );
  }

  Widget _buildStep1() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            controller: searchController,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: tr("Empfänger suchen"),
              hintText: tr("Name, Klasse, ..."),
              prefixIcon: const Icon(Icons.search),
              suffixIcon: searching
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : null,
            ),
            onChanged: _onSearchChanged,
          ),
        ),
        if (selectedGroups.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final group in selectedGroups)
                    Chip(
                      label: Text(group.label),
                      onDeleted: () => setState(() {
                        selectedGroups.removeWhere((g) => g.sameAs(group));
                        _scheduleDraftSave();
                      }),
                    ),
                ],
              ),
            ),
          ),
        const Divider(),
        Expanded(
          child: searchResults.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      searchController.text.trim().length < 2
                          ? tr("Tippe mindestens zwei Zeichen, um zu suchen.")
                          : searching
                              ? ""
                              : tr("Keine Empfänger gefunden."),
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView.builder(
                  itemCount: searchResults.length,
                  itemBuilder: (context, index) {
                    final group = searchResults[index];
                    return ListTile(
                      title: Text(group.label),
                      subtitle:
                          group.sublabel == null ? null : Text(group.sublabel!),
                      trailing: const Icon(Icons.add),
                      onTap: () => setState(() {
                        selectedGroups.add(group);
                        _scheduleDraftSave();
                        searchResults = searchResults
                            .where((r) => !r.sameAs(group))
                            .toList();
                      }),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildStep2() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      children: [
        // No setState per keystroke: rebuilding the page (recipient list
        // included) on every letter made the keyboard slow to come back on
        // Android, and the second tap then selected text (#19). Only the send
        // button listens to the fields.
        TextField(
          controller: subjectController,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(labelText: tr("Betreff")),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: textController,
          textCapitalization: TextCapitalization.sentences,
          keyboardType: TextInputType.multiline,
          decoration: InputDecoration(
            labelText: tr("Nachricht"),
            alignLabelWithHint: true,
          ),
          minLines: 6,
          maxLines: 14,
        ),
        const SizedBox(height: 8),
        _attachmentSection(),
        const SizedBox(height: 8),
        if (types != null && types!.types.length > 1)
          DropdownButtonFormField<MessageSendType>(
            value: selectedType,
            decoration: InputDecoration(labelText: tr("Art")),
            items: [
              for (final type in types!.types)
                DropdownMenuItem(value: type, child: Text(type.label)),
            ],
            onChanged: (value) => setState(() => selectedType = value),
          ),
        if (types != null && types!.permissions.length > 1) ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<MessagePermission>(
            value: selectedPermission,
            decoration: InputDecoration(labelText: tr("Sichtbarkeit")),
            items: [
              for (final permission in types!.permissions)
                DropdownMenuItem(
                    value: permission, child: Text(permission.label)),
            ],
            onChanged: (value) => setState(() => selectedPermission = value),
          ),
        ],
        const SizedBox(height: 24),
        Row(
          children: [
            Expanded(
              child: Text(
                tr("Empfänger ({0})", [_selectedRecipientCount]),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            TextButton(
              onPressed: () => setState(() {
                for (final group in detailGroups) {
                  for (final detail in group.details) {
                    if (!detail.disabled) detail.selected = true;
                  }
                }
              }),
              child: Text(tr("Alle")),
            ),
            TextButton(
              onPressed: () => setState(() {
                for (final group in detailGroups) {
                  for (final detail in group.details) {
                    detail.selected = false;
                  }
                }
              }),
              child: Text(tr("Keine")),
            ),
          ],
        ),
        for (final group in detailGroups)
          ExpansionTile(
            title: Text(group.label),
            subtitle: Text(
              tr("{0} von {1} ausgewählt", [
                group.details.where((d) => d.selected).length,
                group.details.length
              ]),
            ),
            children: [
              for (final detail in group.details)
                CheckboxListTile(
                  dense: true,
                  title: Text(detail.label),
                  value: detail.selected,
                  onChanged: detail.disabled
                      ? null
                      : (value) =>
                          setState(() => detail.selected = value ?? false),
                ),
            ],
          ),
      ],
    );
  }
}

/// A message being written, kept until it is sent or thrown away.
class MessageDraft {
  const MessageDraft({
    required this.subject,
    required this.text,
    this.groups = const [],
  });

  final String subject;
  final String text;

  /// The chosen recipient groups, as the register sent them.
  final List<Map<dynamic, dynamic>> groups;

  bool get isEmpty => text.trim().isEmpty && groups.isEmpty;

  Map<String, Object?> toJson() =>
      {"subject": subject, "text": text, "groups": groups};

  static MessageDraft? fromJson(Object? json) {
    if (json is! Map) return null;
    return MessageDraft(
      subject: json["subject"] as String? ?? "",
      text: json["text"] as String? ?? "",
      groups: [
        for (final g in json["groups"] as List? ?? const <Object?>[])
          if (g is Map) g,
      ],
    );
  }
}

/// Where the drafts live: one per kind of message (new, a reply to a
/// message, a forward of one), on this device.
class MessageDrafts {
  MessageDrafts._();

  static String _key(String draftKey) => "message_draft_$draftKey";

  static Future<MessageDraft?> load(String draftKey) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key(draftKey));
      if (raw == null) return null;
      final draft = MessageDraft.fromJson(jsonDecode(raw));
      return draft == null || draft.isEmpty ? null : draft;
    } catch (_) {
      return null;
    }
  }

  /// Saves [draft], or forgets it when there is nothing in it.
  static Future<void> save(String draftKey, MessageDraft draft) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (draft.isEmpty) {
        await prefs.remove(_key(draftKey));
      } else {
        await prefs.setString(_key(draftKey), jsonEncode(draft.toJson()));
      }
    } catch (_) {
      // A draft that cannot be saved must not get in the way of writing.
    }
  }

  static Future<void> delete(String draftKey) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key(draftKey));
    } catch (_) {}
  }
}
