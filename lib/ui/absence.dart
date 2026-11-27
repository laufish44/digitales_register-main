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
import 'package:dr/container/absence_group_container.dart';
import 'package:dr/data.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class AbsenceGroupWidget extends StatelessWidget {
  final AbsencesViewModel vm;

  /// Opens the justification dialog. Null when justifying is turned off.
  final VoidCallback? onJustify;

  const AbsenceGroupWidget({super.key, required this.vm, this.onJustify});
  @override
  Widget build(BuildContext context) {
    const divider = Row(
      children: [
        Spacer(),
        Flexible(
          flex: 48,
          child: Divider(
            height: 8,
          ),
        ),
        Spacer(),
      ],
    );

    return Card(
      shape: RoundedRectangleBorder(
        side: vm.justified == AbsenceJustified.notYetJustified ||
                vm.justified == AbsenceJustified.notJustified
            ? const BorderSide(color: Colors.red)
            : const BorderSide(color: Colors.green, width: 0),
        borderRadius: BorderRadius.circular(16),
      ),
      color: Colors.transparent,
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(8.0),
        child: Column(
          children: <Widget>[
            if (vm.reason != null) ...[
              Text(vm.reason!),
              divider,
            ],
            if (vm.note != null) ...[
              Text(vm.note!),
              divider,
            ],
            Text(
              vm.fromTo,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(
              vm.duration,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            divider,
            Text(
              vm.justifiedString,
              textAlign: TextAlign.center,
            ),
            if (onJustify != null)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: onJustify,
                  icon: const Icon(Icons.edit_note),
                  label: Text(
                    vm.justified == AbsenceJustified.notYetJustified ||
                            vm.justified == AbsenceJustified.notJustified
                        ? tr("Entschuldigen")
                        : tr("Bearbeiten"),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class FutureAbsenceWidget extends StatelessWidget {
  final FutureAbsence absence;

  /// Withdraws the announced absence. Null when that is turned off.
  final VoidCallback? onRemove;

  const FutureAbsenceWidget({
    super.key,
    required this.absence,
    this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    var fromTo = "";
    if (absence.startDate == absence.endDate) {
      fromTo +=
          "${DateFormat("EE d.M.yyyy", dateLocale).format(absence.startDate)}, ";
      if (absence.startHour == absence.endHour) {
        fromTo += "${absence.startHour}. h";
      } else {
        fromTo += "${absence.startHour}. - ${absence.endHour}. h";
      }
    } else {
      fromTo +=
          "${DateFormat("EE d.M.yyyy", dateLocale).format(absence.startDate)} ${absence.startHour}. h - ${DateFormat("EE d.M.yyyy", dateLocale).format(absence.endDate)} ${absence.endHour}. h ";
    }

    String justifiedString;
    switch (absence.justified) {
      case AbsenceJustified.justified:
        justifiedString = tr("Entschuldigt");
      case AbsenceJustified.forSchool:
        justifiedString = tr("Im Auftrag der Schule (entschuldigt)");
      case AbsenceJustified.notJustified:
        justifiedString = tr("Nicht entschuldigt");
      default:
        justifiedString = tr("Noch nicht entschuldigt");
    }

    const divider = Row(
      children: [
        Spacer(),
        Flexible(
          flex: 48,
          child: Divider(
            height: 8,
          ),
        ),
        Spacer(),
      ],
    );

    return Card(
      shape: RoundedRectangleBorder(
        side: absence.justified == AbsenceJustified.notYetJustified ||
                absence.justified == AbsenceJustified.notJustified
            ? const BorderSide(color: Colors.red)
            : const BorderSide(color: Colors.green, width: 0),
        borderRadius: BorderRadius.circular(16),
      ),
      color: Colors.transparent,
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(8.0),
        child: Column(
          children: <Widget>[
            if (absence.note != null) ...[
              Text(absence.note!),
              divider,
            ],
            if (absence.reason != null) ...[
              Text(absence.reason!),
              divider,
            ],
            Text(
              fromTo,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            divider,
            if (absence.reasonTimestamp != null &&
                absence.reasonSignature != null)
              Text(
                tr("{0} als „{1}“ eingetragen", [
                  DateFormat(tr("EE d.M.yyyy 'um' HH:mm"), dateLocale)
                      .format(absence.reasonTimestamp!),
                  absence.reasonSignature
                ]),
              ),
            divider,
            Text(justifiedString),
            if (onRemove != null)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: onRemove,
                  icon: const Icon(Icons.delete_outline),
                  label: Text(tr("Entfernen")),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
