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
import 'package:deleteable_tile/deleteable_tile.dart';
import 'package:dr/data.dart';
import 'package:dr/main.dart';
import 'package:dr/ui/last_fetched_overlay.dart';
import 'package:dr/utc_date_time.dart';
import 'package:dr/util.dart';
import 'package:flutter/material.dart' hide Notification;
import 'package:intl/intl.dart';

class NotificationPage extends StatelessWidget {
  final List<Notification> notifications;
  final SingleArgumentVoidCallback<Notification> deleteNotification;
  final SingleArgumentVoidCallback<int> goToMessage;
  final VoidCallback deleteAllNotifications;
  final bool noInternet;
  final UtcDateTime? lastFetched;

  /// Every notification seen, also the read ones (#27).
  final List<Notification> history;

  const NotificationPage({
    super.key,
    required this.notifications,
    required this.deleteNotification,
    required this.deleteAllNotifications,
    required this.noInternet,
    required this.goToMessage,
    required this.lastFetched,
    this.history = const [],
  });

  void _openHistory(BuildContext context) => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => NotificationHistoryPage(
            history: history,
            unreadIds: {for (final n in notifications) n.id},
            goToMessage: goToMessage,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr("Benachrichtigungen")),
        actions: [
          IconButton(
            icon: const Icon(Icons.history),
            tooltip: tr("Verlauf"),
            onPressed: () => _openHistory(context),
          ),
        ],
      ),
      body: LastFetchedOverlay(
        lastFetched: lastFetched,
        noInternet: noInternet,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: notifications.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        tr("Keine neuen Benachrichtigungen"),
                        style: Theme.of(context).textTheme.headlineMedium,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.history),
                        label: Text(tr("Verlauf anzeigen")),
                        onPressed: () => _openHistory(context),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  // For some reason the outgoing animation is not triggered if we don't add this key
                  key: const ValueKey("notifications list"),
                  itemCount: notifications.length + 1,
                  itemBuilder: (_, n) {
                    if (n == 0) {
                      return Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: noInternet ? null : deleteAllNotifications,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(tr("Alle gelesen")),
                              SizedBox(width: 8),
                              Icon(Icons.done_all),
                            ],
                          ),
                        ),
                      );
                    }
                    n -= 1;
                    return NotificationWidget(
                      key: ObjectKey(notifications[n]),
                      notification: notifications[n],
                      onDelete: deleteNotification,
                      noInternet: noInternet,
                      goToMessage: goToMessage,
                      isLast: notifications.length == 1,
                    );
                  },
                ),
        ),
      ),
    );
  }
}

/// All notifications the app has seen, read or not, newest first.
class NotificationHistoryPage extends StatelessWidget {
  const NotificationHistoryPage({
    super.key,
    required this.history,
    required this.unreadIds,
    required this.goToMessage,
  });

  final List<Notification> history;
  final Set<int> unreadIds;
  final SingleArgumentVoidCallback<int> goToMessage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(tr("Verlauf"))),
      body: history.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  tr("Noch keine Benachrichtigungen. Ab jetzt bleibt hier jede "
                      "stehen, auch wenn sie gelesen ist."),
                  style: theme.textTheme.titleMedium,
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView.separated(
              itemCount: history.length,
              separatorBuilder: (_, __) => const Divider(height: 0),
              itemBuilder: (context, i) {
                final n = history[i];
                final unread = unreadIds.contains(n.id);
                final opensMessage = n.type == "message" && n.objectId != null;
                return ListTile(
                  leading: Icon(
                    unread
                        ? Icons.notifications_active
                        : Icons.notifications_none,
                    color: unread ? theme.colorScheme.primary : null,
                  ),
                  title: Text(
                    n.title,
                    style: unread
                        ? const TextStyle(fontWeight: FontWeight.bold)
                        : null,
                  ),
                  subtitle: Text([
                    if (!n.subTitle.isNullOrEmpty) n.subTitle!,
                    DateFormat("d.M.yy H:mm").format(n.timeSent),
                  ].join("\n")),
                  isThreeLine: !n.subTitle.isNullOrEmpty,
                  trailing: opensMessage ? const Icon(Icons.exit_to_app) : null,
                  onTap: opensMessage ? () => goToMessage(n.objectId!) : null,
                );
              },
            ),
    );
  }
}

class NotificationWidget extends StatelessWidget {
  final Notification notification;
  final bool? noInternet;
  final SingleArgumentVoidCallback<Notification> onDelete;
  final SingleArgumentVoidCallback<int> goToMessage;
  final bool isLast;

  const NotificationWidget({
    super.key,
    required this.notification,
    required this.onDelete,
    required this.noInternet,
    required this.goToMessage,
    required this.isLast,
  });
  @override
  Widget build(BuildContext context) {
    return Deleteable(
      showEntryAnimation: false,
      showExitAnimation: !isLast,
      builder: (context, delete) => Card(
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: Colors.grey, width: 0),
          borderRadius: BorderRadius.circular(16),
        ),
        color: Colors.transparent,
        elevation: 0,
        child: Padding(
          padding: const EdgeInsets.all(8.0),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        notification.title,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    if (!notification.subTitle.isNullOrEmpty)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          notification.subTitle!,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(left: 2.0),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          DateFormat("d.M.yy H:mm")
                              .format(notification.timeSent),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (notification.type != "message")
                IconButton(
                  icon: const Icon(
                    Icons.done,
                  ),
                  tooltip: tr("Gelesen"),
                  onPressed: noInternet!
                      ? null
                      : () async {
                          await delete();
                          onDelete(notification);
                        },
                )
              else
                IconButton(
                  icon: const Icon(
                    Icons.exit_to_app,
                  ),
                  tooltip: tr("Zu Mitteilungen wechseln"),
                  onPressed: () => goToMessage(notification.objectId!),
                )
            ],
          ),
        ),
      ),
    );
  }
}
