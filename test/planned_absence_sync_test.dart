import 'package:dr/planned_absence_sync.dart';
import 'package:dr/planned_absences.dart';
import 'package:dr/utc_date_time.dart';
import 'package:test/test.dart';

void main() {
  final plan = PlannedAbsence(
    id: "1764000000000-42",
    date: UtcDateTime(2026, 12, 4),
    fromHour: 1,
    toHour: 6,
    reason: "Arzttermin | Zahnarzt",
    signature: "Max Muster",
    autoEnter: true,
    sendAt: DateTime(2026, 12, 4, 8, 5),
  );

  test("a plan survives the trip through the register", () {
    final text = encodePlanMarker(plan);
    expect(isPlanMarkerText(text), isTrue);
    expect(text.length, lessThanOrEqualTo(210));
    final back = decodePlanMarker(text, plan.date, 99)!;
    expect(back.id, plan.id);
    expect(back.fromHour, 1);
    expect(back.toHour, 6);
    expect(back.sendAt, plan.sendAt);
    expect(back.autoEnter, isTrue);
    expect(back.signature, "Max Muster");
    expect(back.reason, "Arzttermin | Zahnarzt");
    expect(back.remoteId, 99);
  });

  test("a long reason is cut to what the register keeps", () {
    final long = PlannedAbsence(
      id: plan.id,
      date: plan.date,
      fromHour: 1,
      toHour: 2,
      reason: "x" * 400,
      signature: "Max Muster",
      autoEnter: false,
      sendAt: plan.sendAt,
    );
    expect(encodePlanMarker(long).length, lessThanOrEqualTo(210));
  });

  test("a recorded or announced absence counts as already entered", () {
    final registered = {
      "futureAbsences": [
        {
          "startDate": "2026-12-04",
          "endDate": "2026-12-04",
          "startTime": 3,
          "endTime": 4
        }
      ],
      "absences": [],
    };
    expect(alreadyInRegister(registered, plan), isTrue);
    expect(alreadyInRegister({"futureAbsences": [], "absences": []}, plan),
        isFalse);
  });
}
