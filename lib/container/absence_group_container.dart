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
import 'package:dr/actions/app_actions.dart';
import 'package:dr/app_state.dart';
import 'package:dr/data.dart';
import 'package:dr/ui/absence.dart';
import 'package:flutter/material.dart';
import 'package:flutter_built_redux/flutter_built_redux.dart';
import 'package:intl/intl.dart';

class AbsenceGroupContainer extends StatelessWidget {
  final int group;

  /// Opens the justification dialog. Null when justifying is turned off.
  final VoidCallback? onJustify;

  const AbsenceGroupContainer({
    super.key,
    required this.group,
    this.onJustify,
  });
  @override
  Widget build(BuildContext context) {
    return StoreConnection<AppState, AppActions, AbsencesViewModel>(
      builder: (context, vm, actions) {
        return AbsenceGroupWidget(vm: vm, onJustify: onJustify);
      },
      connect: (state) {
        final absenceGroup = state.absencesState.absences[group];
        final first = absenceGroup.absences.last; //<--- flip is intentional
        final last = absenceGroup.absences.first; //<---
        var fromTo = "";
        if (first.date == last.date) {
          fromTo +=
              "${DateFormat("EE d.M.yyyy", dateLocale).format(first.date)}, ";
          if (first == last) {
            fromTo += "${first.hour}. h";
          } else {
            fromTo += "${first.hour}. - ${last.hour}. h";
          }
        } else {
          fromTo +=
              "${DateFormat("EE d.M.yyyy", dateLocale).format(first.date)} ${first.hour}. h - ${DateFormat("EE d.M.yyyy", dateLocale).format(last.date)} ${last.hour}. h ";
        }
        var duration = "";
        if (absenceGroup.hours != 0) {
          duration += tr("{0} Schulstunden", [absenceGroup.hours]);
        }
        if (absenceGroup.minutes != 0) {
          if (duration != "") duration += ", ";
          duration += tr("{0} Minuten", [absenceGroup.minutes]);
        }
        String justifiedString;
        switch (absenceGroup.justified) {
          case AbsenceJustified.justified:
            justifiedString = absenceGroup.reasonSignature != null &&
                    absenceGroup.reasonTimestamp != null
                ? tr("{0} als „{1}“ entschuldigt", [
                    DateFormat(tr("EE d.M.yyyy 'um' HH:mm"), dateLocale)
                        .format(absenceGroup.reasonTimestamp!),
                    absenceGroup.reasonSignature
                  ])
                : tr("entschuldigt");
          case AbsenceJustified.forSchool:
            justifiedString = tr("Im Auftrag der Schule (entschuldigt)");
          case AbsenceJustified.notJustified:
            justifiedString = tr("Nicht entschuldigt");
          default:
            justifiedString = tr("Noch nicht entschuldigt");
        }
        return AbsencesViewModel(
          fromTo,
          duration,
          justifiedString,
          absenceGroup.reason,
          absenceGroup.justified,
          absenceGroup.note,
        );
      },
    );
  }
}

class AbsencesViewModel {
  final String fromTo;
  final String duration;
  final String justifiedString;
  final String? reason;
  final String? note;
  final AbsenceJustified justified;

  AbsencesViewModel(
    this.fromTo,
    this.duration,
    this.justifiedString,
    this.reason,
    this.justified,
    this.note,
  );
}
