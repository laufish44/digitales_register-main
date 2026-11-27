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
import 'package:flutter/material.dart';

class NotificationIcon extends StatelessWidget {
  final int notifications;
  final VoidCallback onTap;

  const NotificationIcon(
      {super.key, required this.notifications, required this.onTap});
  @override
  Widget build(BuildContext context) {
    // Always there, so the history (#27) can be reached without anything new.
    return notifications != 0
        ? IconButton(
            visualDensity: VisualDensity.standard,
            tooltip: tr("Benachrichtigungen"),
            icon: badge.Badge(
              badgeContent: Text(
                notifications.toString(),
                style: const TextStyle(color: Colors.white),
              ),
              position: badge.BadgePosition.bottomEnd(),
              child: const Icon(Icons.notifications),
            ),
            onPressed: onTap,
          )
        : IconButton(
            visualDensity: VisualDensity.standard,
            tooltip: tr("Benachrichtigungen und Verlauf"),
            icon: const Icon(Icons.notifications_none),
            onPressed: onTap,
          );
  }
}
