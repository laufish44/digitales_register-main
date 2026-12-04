// Copyright (C) 2026 Laurin Feichter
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

import 'package:dr/data.dart';
import 'package:dr/i18n.dart';
import 'package:dr/planned_absences.dart';
import 'package:dr/reducer/calendar.dart';
import 'package:dr/utc_date_time.dart';
import 'package:dr/util.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quill_delta_viewer/quill_delta_viewer.dart' show webAddress;
import 'package:shared_preferences/shared_preferences.dart';

Message _message(void Function(MessageBuilder b) extra) => Message((b) {
      b
        ..subject = "Ausflug"
        ..text = '{"ops":[]}'
        ..timeSent = UtcDateTime(2026, 12, 1)
        ..recipientString = ""
        ..fromName = "Schule"
        ..id = 6100
        ..toUserId = 5;
      extra(b);
    });

Map<String, dynamic> _lesson(int hour, int toHour, String subject, int id) =>
    <String, dynamic>{
      "isLesson": 1,
      "hour": hour,
      "lesson": <String, dynamic>{
        "id": id,
        "date": "2026-12-03",
        "hour": hour,
        "toHour": toHour,
        "timeStartObject": <String, dynamic>{"h": "07", "m": "45"},
        "timeEndObject": <String, dynamic>{"h": "08", "m": "35"},
        "rooms": <dynamic>[],
        "teachers": <dynamic>[],
        "subject": <String, dynamic>{"name": subject},
        "homeworkExams": <dynamic>[],
        "lessonContents": <dynamic>[],
      },
    };

void main() {
  group("#39 signing messages", () {
    test("a message to sign with only 'Bestätigen'", () {
      final m = _message((b) => b
        ..showReply = true
        ..signatureRequired = true
        ..responseType = "read");
      expect(m.awaitsSignature, isTrue);
      expect(m.awaitsAgreement, isFalse);
      expect(m.canReply, isTrue);
      expect(m.asksForAgreement, isFalse);
    });

    test("signed or for parents: nothing to do", () {
      expect(
          _message((b) => b
            ..showReply = true
            ..signatureRequired = true
            ..needsSignature = false).canReply,
          isFalse);
      expect(
          _message((b) => b
            ..showReply = true
            ..signatureRequired = true
            ..needsParentSignature = true).canReply,
          isFalse);
    });

    test("agreement with a signature", () {
      final m = _message((b) => b
        ..showReply = true
        ..responseRequired = true
        ..signatureRequired = true
        ..responseType = "agree");
      expect(m.awaitsAgreement, isTrue);
      expect(m.awaitsSignature, isTrue);
      expect(m.asksForAgreement, isTrue);
    });
  });

  group("#41 language like the device", () {
    test("the first supported device language wins", () {
      expect(resolveLanguage("system", device: ["fr", "it", "de"]), "it");
      expect(resolveLanguage("system", device: ["EN"]), "en");
    });
    test("nothing supported: German", () {
      expect(resolveLanguage("system", device: ["fr", ""]), "de");
    });
    test("a chosen language stays", () {
      expect(resolveLanguage("it", device: ["en"]), "it");
    });
  });

  group("#42 planned absences per account", () {
    test("switching accounts puts the plans of the other one aside", () async {
      SharedPreferences.setMockInitialValues({});
      expect(await PlannedAbsenceStore.switchOwner("a@school"), isFalse);
      await PlannedAbsenceStore.add(PlannedAbsence(
        id: "1",
        date: UtcDateTime(2026, 12, 10),
        fromHour: 1,
        toHour: 2,
        reason: "Arzttermin",
        signature: "A",
        autoEnter: true,
        sendAt: DateTime(2026, 12, 10, 8),
      ));
      expect(await PlannedAbsenceStore.load(), hasLength(1));

      expect(await PlannedAbsenceStore.switchOwner("b@school"), isTrue);
      expect(await PlannedAbsenceStore.load(), isEmpty);

      await PlannedAbsenceStore.switchOwner("a@school");
      expect((await PlannedAbsenceStore.load()).single.id, "1");
    });
  });

  group("#43 from the fork", () {
    test("parallel lessons are all read", () {
      final state = parseCalendarResponse(<String, dynamic>{
        "2026-12-03": <String, dynamic>{
          "1": <String, dynamic>{
            "1": <String, dynamic>{"1": _lesson(1, 1, "Mathe", 1)},
          },
          "2": <String, dynamic>{
            "1": <String, dynamic>{
              "2": _lesson(2, 3, "Informatik", 2),
              "4": _lesson(4, 4, "Deutsch", 4),
            },
            "2": <String, dynamic>{
              "2": _lesson(2, 3, "Physik", 3),
              // The same lesson in a second column counts once.
              "4": _lesson(4, 4, "Deutsch", 4),
            },
          },
          "3": <dynamic>[],
        },
      });
      final day = state.days[UtcDateTime(2026, 12, 3)]!;
      expect(day.hours.map((h) => h.subject),
          ["Mathe", "Informatik", "Physik", "Deutsch"]);
      expect(day.toHour, 4);
    });

    test("one faulty entry does not take the others with it", () {
      final parsed = parseEach<int>(<dynamic>[1, "x", 3], (e) => e as int);
      expect(parsed, [1, 3]);
      expect(() => parseEach<int>(<dynamic>["x"], (e) => e as int),
          throwsA(isA<TypeError>()));
      expect(parseEach<int>(<dynamic>[], (e) => e as int), isEmpty);
    });

    test("web addresses in message text", () {
      String? find(String s) => webAddress.firstMatch(s)?.group(0);
      expect(find("siehe www.schule.it."), "www.schule.it");
      expect(find("(https://x.org/a?b=1)"), "https://x.org/a?b=1");
      expect(find("kein Link"), isNull);
    });
  });
}
