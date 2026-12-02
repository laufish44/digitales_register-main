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

  Map<String, Object?> group(List<int> hours, String? reason,
          [String date = "2026-12-04"]) =>
      {
        "date": date,
        "reason": reason,
        "justified": reason == null ? 0 : 1,
        "group": [
          for (final h in hours) {"id": h, "date": date, "hour": h}
        ],
      };

  test("announced lessons are covered, the others are left", () {
    final state = registerCoverage({
      "futureAbsences": [
        {
          "startDate": "2026-12-04",
          "endDate": "2026-12-04",
          "startTime": 3,
          "endTime": 4
        }
      ],
      "absences": [],
    }, plan);
    expect(state.covered, {3, 4});
    expect(state.unjustified, isEmpty);
  });

  test("a lesson the teacher recorded is justified, not taken as done", () {
    // 8:05, the plan is due: the teacher has just recorded the first lesson.
    final recorded = group([1], null);
    final state = registerCoverage({
      "futureAbsences": [],
      "absences": [
        recorded,
        group([5, 6], null, "2026-12-03"),
      ],
    }, plan);
    expect(state.covered, isEmpty);
    expect(state.unjustified, [recorded]);
    expect(hoursOfGroup(recorded, plan), {1});
    final sent = justifiedGroup(recorded, plan);
    expect(sent["reason"], plan.reason);
    expect(sent["reason_signature"], "Max Muster");
    expect(sent["group"], recorded["group"]);
  });

  test("a recorded lesson with a reason is covered", () {
    final state = registerCoverage({
      "futureAbsences": [],
      "absences": [
        group([1, 2], "Krankheit")
      ],
    }, plan);
    expect(state.covered, {1, 2});
    expect(state.unjustified, isEmpty);
  });

  test("a failed try is repeated ten minutes later, until the day after", () {
    final failed = plan.copyWith(
        status: PlannedAbsenceStatus.failed,
        attempts: 9,
        lastAttempt: DateTime(2026, 12, 4, 8, 30));
    expect(failed.nextTry, DateTime(2026, 12, 4, 8, 40));
  });
}
