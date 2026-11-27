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
import 'package:badges/badges.dart' as badge;
import 'package:built_collection/built_collection.dart';
import 'package:deleteable_tile/deleteable_tile.dart';
import 'package:dr/hidden_entries.dart';
import 'package:dr/school_year.dart' show ExtraSchoolDay, extraSchoolDay;
import 'package:dr/ui/compact_days.dart';
import 'package:dr/ui/current_lesson.dart';
import 'package:dr/ui/dashboard_hints.dart';
import 'package:dr/app_state.dart';
import 'package:dr/container/dashboard_widgets_container.dart';
import 'package:dr/container/days_container.dart';
import 'package:dr/container/homework_filter_container.dart';
import 'package:dr/container/notification_icon_container.dart';
import 'package:dr/container/sidebar_container.dart';
import 'package:dr/data.dart';
import 'package:dr/main.dart';
import 'package:dr/middleware/middleware.dart';
import 'package:dr/reminder_kind.dart';
import 'package:dr/reminder_links.dart';
import 'package:dr/ui/animated_linear_progress_indicator.dart';
import 'package:dr/ui/attachment_actions.dart';
import 'package:dr/ui/dialog.dart';
import 'package:dr/ui/last_fetched_overlay.dart';
import 'package:dr/ui/link_text.dart';
import 'package:dr/ui/no_internet.dart';
import 'package:dr/ui/search_page.dart';
import 'package:dr/ui/teacher_attachment.dart';
import 'package:dr/utc_date_time.dart';
import 'package:dr/util.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:intl/intl.dart';
import 'package:responsive_scaffold/responsive_scaffold.dart';
import 'package:scroll_to_index/scroll_to_index.dart';
import 'package:tuple/tuple.dart';

typedef AddReminderCallback = void Function(Day day, String reminder);
typedef EditReminderCallback = void Function(
    Homework reminder, Day day, String text);
typedef RemoveReminderCallback = void Function(Homework hw, Day day);
typedef ToggleDoneCallback = void Function(Homework hw, bool done);
typedef MarkAsNotNewOrChangedCallback = void Function(Homework hw);
typedef MarkDeletedHomeworkAsSeenCallback = void Function(Day day);

class DaysWidget extends StatefulWidget {
  final DaysViewModel vm;

  final MarkAsNotNewOrChangedCallback markAsSeenCallback;
  final MarkDeletedHomeworkAsSeenCallback markDeletedHomeworkAsSeenCallback;
  final VoidCallback markAllAsSeenCallback;
  final AddReminderCallback addReminderCallback;
  final EditReminderCallback editReminderCallback;
  final RemoveReminderCallback removeReminderCallback;
  final VoidCallback onSwitchFuture;
  final ToggleDoneCallback toggleDoneCallback;
  final VoidCallback setDoNotAskWhenDeleteCallback;
  final VoidCallback refresh;
  final VoidCallback refreshNoInternet;
  final AttachmentCallback onOpenAttachment;
  final AttachmentCallback onSaveAttachmentAs;
  final AttachmentCallback onCopyAttachment;

  const DaysWidget({
    super.key,
    required this.vm,
    required this.markAsSeenCallback,
    required this.markDeletedHomeworkAsSeenCallback,
    required this.addReminderCallback,
    required this.editReminderCallback,
    required this.removeReminderCallback,
    required this.markAllAsSeenCallback,
    required this.onSwitchFuture,
    required this.toggleDoneCallback,
    required this.setDoNotAskWhenDeleteCallback,
    required this.refresh,
    required this.refreshNoInternet,
    required this.onOpenAttachment,
    required this.onSaveAttachmentAs,
    required this.onCopyAttachment,
  });
  @override
  _DaysWidgetState createState() => _DaysWidgetState();
}

class _DaysWidgetState extends State<DaysWidget> {
  final controller = AutoScrollController(suggestedRowHeight: 100);

  bool _afterFirstFrame = false;

  final List<int> _targets = [];
  final List<int> _focused = [];
  final Map<int, int> _dayStartIndices = {};
  final Map<int, Homework> _homeworkIndexes = {};
  final Map<int, Day> _dayIndexes = {};

  final ValueNotifier<bool> _showScrollUp = ValueNotifier(false);

  void _updateShowScrollUp() {
    if (controller.hasClients) {
      _showScrollUp.value = controller.offset > 250;
    }
  }

  double? _distanceToItem(int item) {
    final ctx = controller.tagMap[item]?.context;
    if (ctx != null) {
      final renderBox = ctx.findRenderObject()! as RenderBox;
      final RenderAbstractViewport viewport =
          RenderAbstractViewport.of(renderBox);
      var offsetToReveal = viewport.getOffsetToReveal(renderBox, 0.5).offset;
      if (offsetToReveal < 0) offsetToReveal = 0;
      final currentOffset = controller.offset;
      return (offsetToReveal - currentOffset).abs();
    }
    return null;
  }

  void _updateReachedHomeworks() {
    for (final target in _targets.toList()) {
      final distance = _distanceToItem(target);
      if (distance != null && distance < 50) {
        _focused.add(target);
        _targets.remove(target);
        controller.highlight(
          target,
          highlightDuration: const Duration(milliseconds: 500),
          cancelExistHighlights: false,
        );
        if (_targets.isEmpty) setState(() {});
      }
    }
    for (final focusedItem in _focused.toList()) {
      final distance = _distanceToItem(focusedItem);
      if (distance == null || distance > 50) {
        _focused.remove(focusedItem);
        if (_dayIndexes.containsKey(focusedItem)) {
          widget.markDeletedHomeworkAsSeenCallback(_dayIndexes[focusedItem]!);
        } else if (_homeworkIndexes.containsKey(focusedItem)) {
          widget.markAsSeenCallback(_homeworkIndexes[focusedItem]!);
        } else {
          assert(
            false,
            "A target index should either be a new/changed homework or a day (deleted homework)",
          );
        }
      }
    }
  }

  void update() {
    _updateShowScrollUp();
    _updateReachedHomeworks();
  }

  void updateValues() {
    _targets.clear();
    _focused.clear();
    var index = 0;
    var dayIndex = 0;
    for (final day in widget.vm.days) {
      _dayStartIndices[dayIndex] = index;
      if (day.deletedHomework.any((h) => h.isChanged)) {
        _targets.add(index);
        _dayIndexes[index] = day;
      }
      index++;
      final links = DayReminderLinks.of(day.homework);
      for (final hw in day.homework) {
        // A linked reminder has no tile of its own to scroll to.
        if ((hw.isNew || hw.isChanged) && !links.isLinked(hw)) {
          _targets.add(index);
        }
        _homeworkIndexes[index] = hw;
        index++;
      }
      dayIndex++;
    }
  }

  @override
  void initState() {
    updateValues();
    controller.addListener(() {
      update();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      update();
      _afterFirstFrame = true;
      setState(() {});
    });
    super.initState();
  }

  @override
  void didUpdateWidget(DaysWidget oldWidget) {
    updateValues();
    update();

    super.didUpdateWidget(oldWidget);
  }

  Widget getItem(
    int n, {
    required bool isLast,
    required bool showLastFetched,
  }) {
    if (n == 0) {
      return DashboardHeader(
        future: widget.vm.future,
        onSwitchFuture: widget.onSwitchFuture,
      );
    }
    if (isLast) {
      return const SizedBox(
        height: 160,
      );
    }
    if (n.isEven) {
      return Divider(
        height: widget.vm.compact ? 1 : 16,
      );
    }
    final itemIndex = (n - 1) ~/ 2;
    final dayWidget = DayWidget(
      day: widget.vm.days[itemIndex],
      vm: widget.vm,
      controller: controller,
      index: _dayStartIndices[itemIndex]!,
      addReminderCallback: widget.addReminderCallback,
      editReminderCallback: widget.editReminderCallback,
      removeReminderCallback: widget.removeReminderCallback,
      toggleDoneCallback: widget.toggleDoneCallback,
      setDoNotAskWhenDeleteCallback: widget.setDoNotAskWhenDeleteCallback,
      onOpenAttachment: widget.onOpenAttachment,
      onSaveAttachmentAs: widget.onSaveAttachmentAs,
      onCopyAttachment: widget.onCopyAttachment,
      colorBorders: widget.vm.colorBorders,
      colorTestsInRed: widget.vm.colorTestsInRed,
      subjectThemes: widget.vm.subjectThemes,
      showLastFetched: showLastFetched,
    );
    if (!widget.vm.compact) return dayWidget;
    return CompactDayRow(
      key: ValueKey(widget.vm.days[itemIndex].date),
      day: widget.vm.days[itemIndex],
      holidays: widget.vm.holidays,
      nicks: widget.vm.subjectNicks,
      expanded: dayWidget,
    );
  }

  @override
  Widget build(BuildContext context) {
    final noInternet = widget.vm.noInternet;
    final noEntries = widget.vm.days.isEmpty;
    Widget body;
    if (noEntries) {
      Widget fullScreenBody;
      if (widget.vm.loading) {
        fullScreenBody = const CircularProgressIndicator();
      } else if (noInternet) {
        fullScreenBody = const NoInternet();
      } else {
        fullScreenBody = Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            tr("Keine Einträge vorhanden"),
            style: Theme.of(context).textTheme.headlineMedium,
            textAlign: TextAlign.center,
          ),
        );
      }
      body = Column(
        children: [
          DashboardHeader(
            future: widget.vm.future,
            onSwitchFuture: widget.onSwitchFuture,
          ),
          Expanded(
            child: Center(child: fullScreenBody),
          ),
        ],
      );
    } else {
      UtcDateTime? lastFetched;
      // If not all days were fetched at the same time we want to show a string
      // for each day individually.
      bool daysShouldShowLastFetched = false;
      if (widget.vm.days.first.lastRequested ==
          widget.vm.days.last.lastRequested) {
        lastFetched = widget.vm.days.first.lastRequested;
      } else {
        daysShouldShowLastFetched = true;
      }
      body = LastFetchedOverlay(
        noInternet: widget.vm.noInternet,
        lastFetched: lastFetched,
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          controller: controller,
          // Times two for the divider, minus one because there's no divider after the last item.
          // The first item is the DashboardHeader, the last one a SizedBox (a spacer).
          itemCount: (widget.vm.days.length * 2 - 1) + 2,
          itemBuilder: (context, n) {
            return getItem(
              n,
              isLast: n == (widget.vm.days.length * 2 - 1) + 1,
              showLastFetched:
                  widget.vm.noInternet && daysShouldShowLastFetched,
            );
          },
        ),
      );
      if (!noInternet && !widget.vm.loading) {
        body = RefreshIndicator(
          onRefresh: () async => widget.refresh(),
          child: body,
        );
      }
      body = Stack(
        children: [
          body,
          AnimatedLinearProgressIndicator(show: widget.vm.loading),
        ],
      );
    }
    return ResponsiveScaffold<Pages>(
      key: scaffoldKey,
      homeBody: body,
      onRouteChanged: (route) {
        if (route == Pages.homework) {
          widget.refresh();
        }
      },
      homeFloatingActionButton: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisAlignment: MainAxisAlignment.end,
        children: <Widget>[
          ValueListenableBuilder(
            valueListenable: _showScrollUp,
            builder: (context, bool value, child) {
              if (value) {
                return child!;
              } else {
                return const SizedBox();
              }
            },
            child: FloatingActionButton(
              backgroundColor: Theme.of(context).scaffoldBackgroundColor,
              heroTag: null,
              onPressed: () {
                controller.animateTo(
                  0,
                  duration: const Duration(milliseconds: 500),
                  curve: Curves.decelerate,
                );
              },
              mini: true,
              child: Icon(
                Icons.arrow_drop_up,
                color: Theme.of(context).brightness == Brightness.dark
                    ? Colors.white
                    : Colors.black,
              ),
            ),
          ),
          if (_targets.isNotEmpty || _focused.isNotEmpty)
            FloatingActionButton(
              backgroundColor: Colors.red,
              heroTag: null,
              onPressed: () {
                widget.markAllAsSeenCallback();
              },
              mini: true,
              child: const Icon(Icons.close),
            ),
          // The overview has no cards to jump to.
          if (_targets.isNotEmpty && _afterFirstFrame && !widget.vm.compact)
            FloatingActionButton.extended(
              backgroundColor: Colors.red,
              icon: const Icon(Icons.arrow_drop_down),
              label: Text(tr("Neue Einträge")),
              onPressed: () async {
                await controller.scrollToIndex(
                  _targets.first,
                  preferPosition: AutoScrollPosition.middle,
                );
              },
            ),
        ],
      ),
      homeAppBar: ResponsiveAppBar(
        title: PageTitle(tr("Register")),
        actions: <Widget>[
          if (widget.vm.noInternet)
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
                padding: const EdgeInsets.symmetric(horizontal: 16),
              ),
              onPressed: widget.refreshNoInternet,
              child: Row(
                children: [
                  Text(tr("Keine Verbindung")),
                  SizedBox(width: 8),
                  Icon(Icons.refresh),
                ],
              ),
            ),
          IconButton(
            icon: const Icon(Icons.search),
            tooltip: tr("Suchen"),
            onPressed: () => Navigator.of(context, rootNavigator: true).push(
              MaterialPageRoute<void>(builder: (_) => const SearchPage()),
            ),
          ),
          // Also with nothing new, for the history (#27).
          NotificationIconContainer(),
        ],
      ),
      drawerBuilder: (widgetSelected, goHome, currentSelected, tabletMode) {
        // _widgetSelected is not passed down because routing is done by
        // accessing the ResponsiveScaffoldState via the GlobalKey and calling
        // selectContentWidget on it.
        return SidebarContainer(
          currentSelected: currentSelected,
          goHome: goHome,
          tabletMode: tabletMode,
        );
      },
      homeId: Pages.homework,
      navKey: nestedNavKey,
    );
  }
}

class DashboardHeader extends StatelessWidget {
  final VoidCallback onSwitchFuture;
  final bool future;
  const DashboardHeader({
    super.key,
    required this.future,
    required this.onSwitchFuture,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const DashboardWidgetsContainer(),
        const DashboardHints(),
        _buildFilterRow(context),
      ],
    );
  }

  Widget _buildFilterRow(BuildContext context) {
    return Stack(
      children: [
        HomeworkFilterContainer(),
        Positioned(
          top: 0,
          bottom: 0,
          left: 0,
          right: 0,
          child: Row(
            children: [
              Expanded(
                child: AbsorbPointer(child: Container()),
              ),
              const SizedBox(
                width: 60,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Center(
            child: ElevatedButton(
              onPressed: onSwitchFuture,
              child: Text(
                future ? tr("Vergangenheit") : tr("Zukunft"),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class DayWidget extends StatelessWidget {
  final DaysViewModel vm;

  final AddReminderCallback addReminderCallback;
  final EditReminderCallback editReminderCallback;
  final RemoveReminderCallback removeReminderCallback;
  final ToggleDoneCallback toggleDoneCallback;
  final VoidCallback setDoNotAskWhenDeleteCallback;
  final AttachmentCallback onOpenAttachment;
  final AttachmentCallback onSaveAttachmentAs;
  final AttachmentCallback onCopyAttachment;
  final bool colorBorders, colorTestsInRed;
  final BuiltMap<String, SubjectTheme> subjectThemes;

  final Day day;

  final AutoScrollController controller;
  final int index;

  final bool showLastFetched;

  const DayWidget({
    super.key,
    required this.day,
    required this.vm,
    required this.controller,
    required this.index,
    required this.addReminderCallback,
    required this.editReminderCallback,
    required this.removeReminderCallback,
    required this.toggleDoneCallback,
    required this.setDoNotAskWhenDeleteCallback,
    required this.onOpenAttachment,
    required this.onSaveAttachmentAs,
    required this.onCopyAttachment,
    required this.colorBorders,
    required this.subjectThemes,
    required this.colorTestsInRed,
    required this.showLastFetched,
  });

  /// Asks for the text of an own entry.
  ///
  /// With [chooseKind] a switch below the text decides whether it is a
  /// homework, a plain reminder or a test (#32); the returned text then
  /// carries the kind's marker (reminder_kind.dart).
  Future<String?> showEnterReminderDialog(
    BuildContext context, {
    String initial = "",
    String? title,
    bool chooseKind = false,
    ReminderKind initialKind = ReminderKind.homework,
  }) async {
    return showDialog(
      context: context,
      builder: (context) {
        String message = initial;
        var kind = initialKind;
        final controller = TextEditingController(text: initial);
        return StatefulBuilder(builder: (context, setState) {
          final unchanged = message == initial && kind == initialKind;
          final save = message.trim().isEmpty || unchanged
              ? null
              : () => Navigator.pop(
                    context,
                    chooseKind ? withReminderKind(message, kind) : message,
                  );
          return SubmitShortcut(
            onSubmit: save,
            child: InfoDialog(
              title: Text(title ?? tr("Eintrag")),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: controller,
                    autofocus: true,
                    maxLines: null,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (msg) {
                      setState(() => message = msg);
                    },
                    decoration: InputDecoration(
                      hintText: switch (kind) {
                        ReminderKind.homework => tr("zB. Buch S. 42 Nr. 3"),
                        ReminderKind.memo => tr("zB. Turnsachen mitnehmen"),
                        ReminderKind.test => tr("zB. Test Kapitel 4"),
                      },
                      helperText: submitShortcutHint,
                    ),
                  ),
                  if (chooseKind) ...[
                    const SizedBox(height: 16),
                    // Scales down on narrow phones instead of overflowing.
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: SegmentedButton<ReminderKind>(
                        segments: [
                          ButtonSegment(
                            value: ReminderKind.homework,
                            label: Text(tr("Hausaufgabe")),
                            icon: Icon(Icons.assignment_outlined),
                          ),
                          ButtonSegment(
                            value: ReminderKind.memo,
                            label: Text(tr("Erinnerung")),
                            icon: Icon(Icons.sticky_note_2_outlined),
                          ),
                          ButtonSegment(
                            value: ReminderKind.test,
                            label: Text(tr("Prüfung")),
                            icon: Icon(Icons.warning_amber_rounded),
                          ),
                        ],
                        selected: {kind},
                        showSelectedIcon: false,
                        onSelectionChanged: (selection) =>
                            setState(() => kind = selection.first),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      switch (kind) {
                        ReminderKind.homework =>
                          tr("Wie eine Hausaufgabe: zum Abhaken, zählt bei "
                              "„Demnächst“ und im Wochenfortschritt."),
                        ReminderKind.memo => tr(
                            "Nur eine kleine Notiz auf der Hausaufgaben-Seite – "
                            "zählt sonst nirgends."),
                        ReminderKind.test =>
                          tr("Eine Prüfung, die nicht im Register steht: rot "
                              "markiert und zählt wie eine echte."),
                      },
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () {
                    Navigator.pop(context);
                  },
                  child: Text(tr("Abbrechen")),
                ),
                ElevatedButton(
                  onPressed: save,
                  child: Text(
                    tr("Speichern"),
                  ),
                ),
              ],
            ),
          );
        });
      },
    );
  }

  /// Placeholder that keeps the running index in step; renders nothing.
  Widget _skip(int index) => const SizedBox.shrink();

  /// Ticking an entry ticks the reminders that belong to it as well (#10).
  void _toggle(Homework hw, DayReminderLinks links) {
    final done = !hw.checked;
    toggleDoneCallback(hw, done);
    for (final reminder in links.remindersOf(hw)) {
      if (reminder.checkable && reminder.checked != done) {
        toggleDoneCallback(reminder, done);
      }
    }
  }

  Future<void> _edit(BuildContext context, Homework reminder) async {
    final linkKey = linkKeyIn(reminder.subtitle);
    final linked = linkKey != null;
    final text = await showEnterReminderDialog(
      context,
      initial: reminderTextOf(reminder.subtitle),
      title: tr("Eintrag bearbeiten"),
      // A note to a teacher's entry stays a note.
      chooseKind: !linked,
      initialKind: reminderKindOf(reminder),
    );
    if (text == null) return;
    // Keep the link to the entry the reminder belongs to.
    editReminderCallback(
      reminder,
      day,
      linkKey == null ? text.trim() : "${text.trim()} [#$linkKey]",
    );
  }

  Future<void> _addNote(BuildContext context, Homework entry) async {
    final text = await showEnterReminderDialog(
      context,
      title: tr("Notiz zu {0}", [entry.label ?? entry.title]),
    );
    if (text == null) return;
    addReminderCallback(day, linkedReminderText(text, entry));
  }

  @override
  Widget build(BuildContext context) {
    var i = index;
    final links = DayReminderLinks.of(day.homework);
    final kind = dayKind(day.date, vm.holidays);
    final theme = Theme.of(context);
    return Column(
      children: <Widget>[
        SizedBox(
          height: 48,
          child: Row(
            children: <Widget>[
              // The heading may shrink, so a long holiday name is cut instead
              // of overflowing; "+" stays at the far end.
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Padding(
                        padding: const EdgeInsets.only(left: 15),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  day.displayName,
                                  style: theme.textTheme.titleLarge?.copyWith(
                                    color: kind.color(theme),
                                  ),
                                ),
                                if (kind.label != null) ...[
                                  const SizedBox(width: 8),
                                  Icon(kind.icon,
                                      size: 16, color: kind.color(theme)),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      kind.label!,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.labelMedium
                                          ?.copyWith(color: kind.color(theme)),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            if (showLastFetched)
                              Text(
                                tr("Zuletzt synchronisiert {0}.",
                                    [formatTimeAgo(day.lastRequested)]),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (day.deletedHomework.isNotEmpty)
                      AutoScrollTag(
                        controller: controller,
                        index: index,
                        key: ValueKey(index),
                        highlightColor: Colors.grey.withOpacity(0.5),
                        child: IconButton(
                          icon: badge.Badge(
                            badgeContent: Icon(
                              Icons.delete,
                              size: 15,
                              color: day.deletedHomework.any((h) => h.isChanged)
                                  ? Colors.white
                                  : null,
                            ),
                            badgeStyle: badge.BadgeStyle(
                              badgeColor: day.deletedHomework
                                      .any((h) => h.isChanged)
                                  ? Colors.red
                                  : Theme.of(context).scaffoldBackgroundColor,
                              padding: EdgeInsets.zero,
                              elevation: 0,
                            ),
                            badgeAnimation: badge.BadgeAnimation.slide(
                              toAnimate:
                                  day.deletedHomework.any((h) => h.isChanged),
                            ),
                            position: badge.BadgePosition.topStart(),
                            child: const Icon(Icons.info_outline),
                          ),
                          onPressed: () {
                            showDialog<void>(
                              context: context,
                              builder: (context) {
                                return InfoDialog(
                                  title: Text(tr("Gelöschte Einträge")),
                                  content: SingleChildScrollView(
                                    child: Column(
                                      children: day.deletedHomework
                                          .map(
                                            (i) => ItemWidget(
                                              item: i,
                                              isDeletedView: true,
                                              colorBorder: colorBorders,
                                              subjectThemes: subjectThemes,
                                              colorTestsInRed: colorTestsInRed,
                                              askWhenDelete: vm.askWhenDelete,
                                              noInternet: vm.noInternet,
                                            ),
                                          )
                                          .toList(),
                                    ),
                                  ),
                                );
                              },
                            );
                          },
                        ),
                      ),
                    if (vm.hidden[day.date]?.isNotEmpty ?? false)
                      _HiddenButton(
                        hidden: vm.hidden[day.date]!.toList(),
                        noInternet: vm.noInternet,
                        onShow: (entry) {
                          final marker = vm.hideMarkers[hideKeyOf(entry)];
                          if (marker != null) {
                            removeReminderCallback(marker, day);
                          }
                        },
                      ),
                  ],
                ),
              ),
              if (vm.showAddReminder)
                IconButton(
                  icon: const Icon(Icons.add),
                  onPressed: vm.noInternet
                      ? null
                      : () async {
                          final message = await showEnterReminderDialog(
                            context,
                            title: tr("Neuer Eintrag"),
                            chooseKind: true,
                          );
                          if (message != null) {
                            addReminderCallback(day, message);
                          }
                        },
                ),
            ],
          ),
        ),
        for (final hw in day.homework)
          // Linked reminders show inside their entry; the index still counts
          // them so it matches the one the scroll targets were made with.
          if (links.isLinked(hw))
            _skip(++i)
          else
            ItemWidget(
              item: hw,
              toggleDone: () => _toggle(hw, links),
              removeThis: () => removeReminderCallback(hw, day),
              setDoNotAskWhenDelete: setDoNotAskWhenDeleteCallback,
              askWhenDelete: vm.askWhenDelete,
              noInternet: vm.noInternet,
              controller: controller,
              index: ++i,
              onOpenAttachment: onOpenAttachment,
              onSaveAttachmentAs: onSaveAttachmentAs,
              onCopyAttachment: onCopyAttachment,
              subjectThemes: subjectThemes,
              colorBorder: colorBorders,
              colorTestsInRed: colorTestsInRed,
              linkedReminders: links.remindersOf(hw),
              onEdit: isReminder(hw) && hw.deleteable && !vm.noInternet
                  ? () => _edit(context, hw)
                  : null,
              onAddNote: !isReminder(hw) &&
                      vm.showAddReminder &&
                      !vm.noInternet &&
                      !hw.deleted
                  ? () => _addNote(context, hw)
                  : null,
              onHide: hideKeyOf(hw) != null && !vm.noInternet && !hw.deleted
                  ? () => addReminderCallback(day, hideMarkerText(hw))
                  : null,
              onEditLinked: vm.noInternet ? null : (r) => _edit(context, r),
              onRemoveLinked:
                  vm.noInternet ? null : (r) => removeReminderCallback(r, day),
              onToggleLinked: vm.noInternet
                  ? null
                  : (r) => toggleDoneCallback(r, !r.checked),
            ),
      ],
    );
  }
}

class ItemWidget extends StatelessWidget {
  final Homework item;
  final VoidCallback? removeThis;
  final VoidCallback? toggleDone;
  final VoidCallback? setDoNotAskWhenDelete;
  final bool askWhenDelete,
      isHistory,
      isDeletedView,
      noInternet,
      isCurrent,
      colorBorder,
      colorTestsInRed;
  final AttachmentCallback? onOpenAttachment;
  final AttachmentCallback? onSaveAttachmentAs;
  final AttachmentCallback? onCopyAttachment;
  final BuiltMap<String, SubjectTheme> subjectThemes;

  final AutoScrollController? controller;
  final int? index;

  /// Own reminders that belong to this entry, shown inside its card (#10).
  final List<Homework> linkedReminders;

  /// Edits this reminder (#11). Null for anything that is not one.
  final VoidCallback? onEdit;

  /// Adds a reminder that belongs to this entry.
  final VoidCallback? onAddNote;

  /// Hides this entry for oneself (see hidden_entries.dart).
  final VoidCallback? onHide;

  final void Function(Homework reminder)? onEditLinked;
  final void Function(Homework reminder)? onRemoveLinked;
  final void Function(Homework reminder)? onToggleLinked;

  const ItemWidget({
    super.key,
    required this.item,
    this.removeThis,
    this.toggleDone,
    required this.askWhenDelete,
    this.setDoNotAskWhenDelete,
    this.isHistory = false,
    this.controller,
    this.index,
    this.isDeletedView = false,
    required this.noInternet,
    this.isCurrent = true,
    this.onOpenAttachment,
    this.onSaveAttachmentAs,
    this.onCopyAttachment,
    required this.colorBorder,
    required this.subjectThemes,
    required this.colorTestsInRed,
    this.linkedReminders = const [],
    this.onEdit,
    this.onAddNote,
    this.onHide,
    this.onEditLinked,
    this.onRemoveLinked,
    this.onToggleLinked,
  });

  /// The text to show: a reminder without the tag that links it.
  String get _subtitle =>
      isReminder(item) ? reminderTextOf(item.subtitle) : item.subtitle;

  Future<Tuple2<bool, bool>> _showConfirmDelete(BuildContext context) async {
    var ask = true;
    final delete = await showDialog<bool>(
      context: context,
      builder: (context) {
        return InfoDialog(
          content: StatefulBuilder(
            builder: (context, setState) => SwitchListTile.adaptive(
              title: Text(tr("Nie fragen")),
              onChanged: (bool value) {
                setState(() => ask = !value);
              },
              value: !ask,
            ),
          ),
          title: Text(tr("Erinnerung löschen?")),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr("Abbrechen")),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(
                tr("Löschen"),
              ),
            )
          ],
        );
      },
    );
    return Tuple2(delete ?? false, ask);
  }

  void _showHistory(BuildContext context) {
    // if we are in the deleted view, show the history for the previous item
    final historyItem = isDeletedView ? item.previousVersion : item;
    showDialog<void>(
      context: context,
      builder: (context) {
        return InfoDialog(
          title: Text(historyItem!.title),
          content: SingleChildScrollView(
            child: Column(
              children: [
                Text(formatChanged(historyItem)),
                if (historyItem.previousVersion != null)
                  ExpansionTile(
                    title: Text(tr("Versionen")),
                    children: <Widget>[
                      ItemWidget(
                        item: historyItem,
                        isHistory: true,
                        colorBorder: colorBorder,
                        subjectThemes: subjectThemes,
                        colorTestsInRed: colorTestsInRed,
                        askWhenDelete: askWhenDelete,
                        noInternet: noInternet,
                      ),
                    ],
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Tuple2<Color, double> _getBorderConfig() {
    if (item.warning && colorTestsInRed) {
      return const Tuple2(Colors.red, 1.5);
    }
    if (colorBorder &&
        item.label != null &&
        subjectThemes.containsKey(item.label!)) {
      return Tuple2(Color(subjectThemes[item.label]!.color), 1.5);
    }
    if (item.type == HomeworkType.grade || item.checked) {
      return const Tuple2(Colors.green, 0);
    }
    return const Tuple2(Colors.grey, 0);
  }

  /// The buttons on the right of the card, one row each.
  ///
  /// Editing and adding a note go into the first row, left of what is already
  /// there, so they make the card a little wider instead of taller.
  List<Widget> _sideButtons(BuildContext context) {
    final rows = <Widget>[
      if (!isHistory && item.label != null)
        IconButton(
          icon: (isDeletedView
                      ? item.previousVersion!.previousVersion
                      : item.previousVersion) !=
                  null
              ? badge.Badge(
                  badgeContent: const Icon(Icons.edit, size: 15),
                  badgeStyle: badge.BadgeStyle(
                    padding: EdgeInsets.zero,
                    badgeColor: isDeletedView
                        ? Theme.of(context).dialogTheme.backgroundColor ??
                            Theme.of(context).scaffoldBackgroundColor
                        : Theme.of(context).scaffoldBackgroundColor,
                    elevation: 0,
                  ),
                  badgeAnimation:
                      const badge.BadgeAnimation.slide(toAnimate: false),
                  child: const Icon(
                    Icons.info_outline,
                  ),
                )
              : const Icon(
                  Icons.info_outline,
                ),
          onPressed: () {
            _showHistory(context);
          },
        ),
      if (item.type == HomeworkType.grade)
        Padding(
          padding: const EdgeInsets.only(right: 8.0),
          child: Text(
            item.gradeFormatted!,
            style: const TextStyle(color: Colors.green, fontSize: 30),
          ),
        )
      else if (!isHistory && !isDeletedView && item.checkable)
        Checkbox(
          visualDensity: VisualDensity.standard,
          activeColor: Colors.green,
          value: item.checked,
          onChanged: noInternet
              ? null
              : (done) {
                  toggleDone!();
                },
        ),
    ];
    final actions = <Widget>[
      if (!isHistory && !isDeletedView && onEdit != null)
        IconButton(
          icon: const Icon(Icons.edit_outlined),
          tooltip: tr("Bearbeiten"),
          onPressed: onEdit,
        ),
      if (!isHistory && !isDeletedView && onAddNote != null)
        IconButton(
          icon: const Icon(Icons.note_add_outlined),
          tooltip: tr("Eigene Notiz dazu"),
          onPressed: onAddNote,
        ),
      if (!isHistory && !isDeletedView && onHide != null)
        IconButton(
          icon: const Icon(Icons.visibility_off_outlined),
          tooltip: tr("Für mich ausblenden – zählt dann nirgends mehr"),
          onPressed: onHide,
        ),
    ];
    if (actions.isEmpty) return rows;
    return [
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [...actions, ...rows.take(1)],
      ),
      ...rows.skip(1),
    ];
  }

  Future<void> _confirmAndDelete(
      BuildContext context, Future<void> Function() delete) async {
    if (askWhenDelete) {
      final confirmationResult = await _showConfirmDelete(context);
      if (confirmationResult.item1 != true) return;
      if (!confirmationResult.item2) setDoNotAskWhenDelete!();
    }
    await delete();
    removeThis!();
  }

  /// A plain reminder (#32): one small line instead of a card.
  Widget _memo(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;
    return Deleteable(
      key: ValueKey(item.id),
      showEntryAnimation:
          now.difference(item.firstSeen) < const Duration(seconds: 1),
      builder: (context, delete) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 1),
        child: Row(
          children: [
            Icon(Icons.sticky_note_2_outlined,
                size: 16, color: theme.colorScheme.secondary),
            const SizedBox(width: 8),
            Expanded(
              child: Opacity(
                opacity: item.checked ? 0.5 : 1,
                child: DefaultTextStyle.merge(
                  style: small?.copyWith(
                    decoration:
                        item.checked ? TextDecoration.lineThrough : null,
                  ),
                  child: LinkText(_subtitle),
                ),
              ),
            ),
            if (onEdit != null)
              IconButton(
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                icon: const Icon(Icons.edit_outlined),
                tooltip: tr("Bearbeiten"),
                onPressed: onEdit,
              ),
            if (item.checkable)
              Checkbox(
                visualDensity: VisualDensity.compact,
                activeColor: Colors.green,
                value: item.checked,
                onChanged: noInternet ? null : (_) => toggleDone!(),
              ),
            if (item.deleteable)
              IconButton(
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                icon: const Icon(Icons.close),
                tooltip: tr("Löschen"),
                onPressed: noInternet
                    ? null
                    : () => _confirmAndDelete(context, delete),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final kind = reminderKindOf(item);
    if (kind == ReminderKind.memo && !isHistory && !isDeletedView) {
      Widget memo = _memo(context);
      if (controller != null && index != null) {
        memo = AutoScrollTag(
          index: index!,
          key: ValueKey(index),
          controller: controller!,
          highlightColor: Colors.grey.withOpacity(0.5),
          child: memo,
        );
      }
      return memo;
    }
    Widget child = Deleteable(
      // this is a new entry or a reminder the user has just entered
      showEntryAnimation:
          now.difference(item.firstSeen) < const Duration(seconds: 1),
      builder: (context, delete) => Card(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        elevation: 0,
        shape: RoundedRectangleBorder(
          side: BorderSide(
            color: _getBorderConfig().item1,
            width: _getBorderConfig().item2,
          ),
          borderRadius: BorderRadius.circular(16),
        ),
        color: Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(
                        left: 8,
                        top: 8,
                        bottom: 6,
                      ),
                      child: Column(
                        children: <Widget>[
                          if (item.label != null)
                            Stack(
                              clipBehavior: Clip.none,
                              children: <Widget>[
                                Center(
                                  child: Text(
                                    item.label!,
                                    textAlign: TextAlign.center,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if ((!isHistory &&
                                        (item.isNew || item.isChanged)) ||
                                    (isHistory && isCurrent))
                                  Positioned(
                                    right: 0,
                                    child: badge.Badge(
                                      badgeStyle: badge.BadgeStyle(
                                        shape: badge.BadgeShape.square,
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      badgeContent: Text(
                                        isHistory && isCurrent
                                            ? tr("aktuell")
                                            : item.isNew
                                                ? tr("neu")
                                                : item.deleted
                                                    ? tr("gelöscht")
                                                    : tr("geändert"),
                                        style: const TextStyle(
                                            color: Colors.white),
                                      ),
                                    ),
                                  )
                              ],
                            ),
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(kind == ReminderKind.test
                                ? tr("Prüfung (selbst eingetragen)")
                                : item.title),
                            subtitle: _subtitle.isNullOrEmpty
                                ? null
                                : LinkText(_subtitle),
                            leading:
                                !isHistory && !isDeletedView && item.deleteable
                                    ? IconButton(
                                        icon: const Icon(Icons.close),
                                        onPressed: noInternet
                                            ? null
                                            : () async {
                                                if (askWhenDelete) {
                                                  final confirmationResult =
                                                      await _showConfirmDelete(
                                                          context);
                                                  final shouldDelete =
                                                      confirmationResult.item1;
                                                  final ask =
                                                      confirmationResult.item2;
                                                  if (shouldDelete == true) {
                                                    if (!ask) {
                                                      setDoNotAskWhenDelete!();
                                                    }
                                                    await delete();
                                                    removeThis!();
                                                  }
                                                } else {
                                                  await delete();
                                                  removeThis!();
                                                }
                                              },
                                        padding: EdgeInsets.zero)
                                    : null,
                          ),
                        ],
                      ),
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: _sideButtons(context),
                  ),
                ],
              ),
              if (!isHistory && !isDeletedView && linkedReminders.isNotEmpty)
                _LinkedReminders(
                  reminders: linkedReminders,
                  // Ticked together with the entry when it can be ticked.
                  ownCheckboxes: !item.checkable,
                  onEdit: onEditLinked,
                  onRemove: onRemoveLinked,
                  onToggle: onToggleLinked,
                ),
              if (isHistory || isDeletedView) ...[
                const Divider(height: 0),
                Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: Text(
                    formatChanged(item),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
              if (item.gradeGroupSubmissions?.isNotEmpty == true) ...[
                const Divider(),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.all(8.0),
                    child: Text(
                        item.gradeGroupSubmissions!.length == 1
                            ? tr("Anhang")
                            : tr("Anhänge"),
                        style: Theme.of(context).textTheme.titleMedium),
                  ),
                ),
                for (final attachment in item.gradeGroupSubmissions!)
                  if (attachment.isFile)
                    AttachmentWidget(
                      ggs: attachment,
                      noInternet: noInternet,
                      openCallback: onOpenAttachment!,
                      saveAsCallback: onSaveAttachmentAs,
                      copyCallback: onCopyAttachment,
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                      child: TeacherAttachment(
                        type: attachment.type,
                        title: attachment.title,
                        text: attachment.text,
                        link: attachment.link,
                      ),
                    )
              ]
            ],
          ),
        ),
      ),
    );
    if (!isHistory && !isDeletedView) {
      child = AutoScrollTag(
        index: index!,
        key: ValueKey(index),
        controller: controller!,
        highlightColor: Colors.grey.withOpacity(0.5),
        child: child,
      );
    }
    return Column(
      key: ValueKey(item.id),
      children: <Widget>[
        child,
        if (isHistory && item.previousVersion != null)
          ItemWidget(
            isHistory: true,
            isCurrent: false,
            item: item.previousVersion!,
            colorBorder: colorBorder,
            subjectThemes: subjectThemes,
            colorTestsInRed: colorTestsInRed,
            askWhenDelete: askWhenDelete,
            noInternet: noInternet,
          ),
      ],
    );
  }
}

/// "2 ausgeblendet" next to a day's heading; opens the list to bring them
/// back.
class _HiddenButton extends StatelessWidget {
  const _HiddenButton({
    required this.hidden,
    required this.noInternet,
    required this.onShow,
  });

  final List<Homework> hidden;
  final bool noInternet;
  final void Function(Homework entry) onShow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TextButton.icon(
      style: TextButton.styleFrom(
        visualDensity: VisualDensity.compact,
        foregroundColor: theme.colorScheme.onSurface.withValues(alpha: 0.6),
      ),
      icon: const Icon(Icons.visibility_off_outlined, size: 16),
      label: Text(tr("{0} ausgeblendet", [hidden.length]),
          style: theme.textTheme.labelMedium),
      onPressed: () => showDialog<void>(
        context: context,
        builder: (context) => InfoDialog(
          title: Text(tr("Ausgeblendet")),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr("Diese Einträge zählen für dich nicht: keine rote Markierung "
                      "im Kalender, nicht in „Demnächst“, nicht in den Widgets."),
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                for (final entry in hidden)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                        [entry.label, entry.title]
                            .whereType<String>()
                            .where((s) => s.isNotEmpty)
                            .join(" · "),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis),
                    subtitle: entry.subtitle.isEmpty
                        ? null
                        : Text(entry.subtitle,
                            maxLines: 2, overflow: TextOverflow.ellipsis),
                    trailing: TextButton(
                      onPressed: noInternet
                          ? null
                          : () {
                              onShow(entry);
                              Navigator.pop(context);
                            },
                      child: Text(tr("Einblenden")),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Whether a day is a school day, a weekend or in the holidays — shown on the
/// day's heading, quietly: weekends only in a muted colour, holidays in a
/// colour of their own with their name. A day with school although it would
/// be free (the Saturday 28 November 2026) stands out on purpose.
class DayKind {
  const DayKind._(this.label, this.icon, this._color,
      {this.isHoliday = false, this.isExtraSchoolDay = false});

  static const school = DayKind._(null, null, null);
  static const weekend = DayKind._(null, null, _muted);

  factory DayKind.holiday(String name) =>
      DayKind._(name, Icons.beach_access_outlined, _holiday, isHoliday: true);

  /// "Schulsamstag – Unterricht wie Freitag, 1.–5. Stunde".
  factory DayKind.extraSchoolDay(ExtraSchoolDay extra) => DayKind._(
      extra.timetableOf == null
          ? tr("{0} – ausnahmsweise Schule", [tr(extra.name)])
          : tr("{0} – Unterricht wie " "{1}" "{2}", [
              tr(extra.name),
              ExtraSchoolDay.weekdayNames[extra.timetableOf],
              extra.lastHour == null
                  ? ""
                  : tr(", 1.–{0}. Stunde", [extra.lastHour])
            ]),
      Icons.priority_high_rounded,
      _extra,
      isExtraSchoolDay: true);

  final String? label;
  final IconData? icon;
  final Color? Function(ThemeData theme)? _color;
  final bool isHoliday;
  final bool isExtraSchoolDay;

  Color? color(ThemeData theme) => _color?.call(theme);

  static Color? _muted(ThemeData theme) =>
      theme.colorScheme.onSurface.withValues(alpha: 0.5);
  static Color? _holiday(ThemeData theme) => theme.colorScheme.tertiary;
  static Color? _extra(ThemeData theme) => Colors.orange.shade700;
}

DayKind dayKind(UtcDateTime date, Iterable<HolidayPeriod> holidays) {
  final day = UtcDateTime(date.year, date.month, date.day);
  final extra = extraSchoolDay(day);
  if (extra != null) return DayKind.extraSchoolDay(extra);
  for (final holiday in holidays) {
    if (holiday.contains(day)) return DayKind.holiday(tr(holiday.name));
  }
  if (day.weekday == DateTime.saturday || day.weekday == DateTime.sunday) {
    return DayKind.weekend;
  }
  return DayKind.school;
}

String formatChanged(Homework hw) {
  String date;
  if (hw.lastNotSeen == null) {
    date = tr("Vor {0}",
        [DateFormat("EEEE, dd.MM, HH:mm,", dateLocale).format(hw.firstSeen)]);
  } else if (toDate(hw.firstSeen) == toDate(hw.lastNotSeen!)) {
    date = tr("Am {0}" " zwischen {1} und {2}", [
      DateFormat("EEEE, dd.MM,", dateLocale).format(hw.firstSeen),
      DateFormat("HH:mm", dateLocale).format(hw.lastNotSeen!),
      DateFormat("HH:mm", dateLocale).format(hw.firstSeen)
    ]);
  } else {
    date = tr("Zwischen {0} " "und {1}", [
      DateFormat("EEEE, dd.MM, HH:mm,", dateLocale).format(hw.lastNotSeen!),
      DateFormat("EEEE, dd.MM, HH:mm,", dateLocale).format(hw.firstSeen)
    ]);
  }
  if (hw.deleted) {
    return tr("{0} gelöscht.", [date]);
  } else if (hw.previousVersion == null) {
    return tr("{0} eingetragen.", [date]);
  } else if (hw.previousVersion!.deleted) {
    return tr("{0} wiederhergestellt.", [date]);
  } else {
    return tr("{0} geändert.", [date]);
  }
}

UtcDateTime toDate(UtcDateTime dateTime) {
  return UtcDateTime(dateTime.year, dateTime.month, dateTime.day);
}

class AttachmentWidget extends StatelessWidget {
  final GradeGroupSubmission ggs;
  final AttachmentCallback openCallback;

  /// Optional so the widget keeps working where only opening is wired up.
  final AttachmentCallback? saveAsCallback;
  final AttachmentCallback? copyCallback;
  final bool noInternet;

  const AttachmentWidget(
      {super.key,
      required this.ggs,
      required this.noInternet,
      required this.openCallback,
      this.saveAsCallback,
      this.copyCallback});
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: Column(
        children: [
          const Divider(
            indent: 16,
            height: 0,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: AttachmentActions(
              name: ggs.originalName,
              enabled: ggs.fileAvailable || !noInternet,
              onOpen: () => openCallback(ggs),
              onSaveAs:
                  saveAsCallback == null ? null : () => saveAsCallback!(ggs),
              onCopy: copyCallback == null ? null : () => copyCallback!(ggs),
            ),
          ),
          AnimatedLinearProgressIndicator(show: ggs.downloading),
        ],
      ),
    );
  }
}

/// The own notes inside an entry's card.
class _LinkedReminders extends StatelessWidget {
  const _LinkedReminders({
    required this.reminders,
    required this.ownCheckboxes,
    this.onEdit,
    this.onRemove,
    this.onToggle,
  });

  final List<Homework> reminders;

  /// Whether each note gets its own checkbox. Not when the entry has one:
  /// then ticking the entry ticks them all.
  final bool ownCheckboxes;
  final void Function(Homework reminder)? onEdit;
  final void Function(Homework reminder)? onRemove;
  final void Function(Homework reminder)? onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        const Divider(height: 1),
        for (final reminder in reminders)
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Row(
              children: [
                Icon(
                  Icons.sticky_note_2_outlined,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: LinkText(
                    reminderTextOf(reminder.subtitle),
                    style: reminder.checked
                        ? const TextStyle(
                            decoration: TextDecoration.lineThrough)
                        : null,
                  ),
                ),
                if (ownCheckboxes && reminder.checkable)
                  Checkbox(
                    activeColor: Colors.green,
                    value: reminder.checked,
                    onChanged:
                        onToggle == null ? null : (_) => onToggle!(reminder),
                  ),
                IconButton(
                  icon: const Icon(Icons.edit_outlined, size: 20),
                  tooltip: tr("Bearbeiten"),
                  onPressed: onEdit == null ? null : () => onEdit!(reminder),
                ),
                if (reminder.deleteable)
                  IconButton(
                    icon: const Icon(Icons.close, size: 20),
                    tooltip: tr("Löschen"),
                    onPressed:
                        onRemove == null ? null : () => onRemove!(reminder),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
