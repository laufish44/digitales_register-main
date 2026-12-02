import 'package:built_redux/built_redux.dart';
import 'package:dr/actions/app_actions.dart';
import 'package:dr/app_state.dart';
import 'package:dr/data.dart';
import 'package:dr/reducer/reducer.dart';
import 'package:dr/utc_date_time.dart';
import 'package:test/test.dart';

Map<String, dynamic> _free() => {
      "1": {
        "1": {
          "1": {"isLesson": 0, "lesson": null, "hour": 1, "linkedHoursCount": 0}
        }
      }
    };

void main() {
  test("a Saturday the register does not list is dropped on the next load",
      () async {
    final store = Store<AppState, AppStateBuilder, AppActions>(
      appReducerBuilder.build(),
      AppState(),
      AppActions(),
    );
    // Left over from an earlier version.
    final stale = UtcDateTime(2026, 12, 19);
    await store.actions.calendarActions.loaded({
      "2026-12-18": _free(),
    });
    store.replaceState(store.state.rebuild((b) => b.calendarState.days[stale] =
        CalendarDay((d) => d
          ..date = stale
          ..lastFetched = UtcDateTime(2026, 12, 1))));
    expect(store.state.calendarState.days.containsKey(stale), isTrue);

    await store.actions.calendarActions.loaded({
      for (final d in [
        "2026-12-14",
        "2026-12-15",
        "2026-12-16",
        "2026-12-17",
        "2026-12-18"
      ])
        d: _free()
    });
    expect(store.state.calendarState.days.keys.map((d) => d.weekday),
        everyElement(lessThan(6)));
  });

  test("the school Saturday stays", () async {
    final store = Store<AppState, AppStateBuilder, AppActions>(
      appReducerBuilder.build(),
      AppState(),
      AppActions(),
    );
    await store.actions.calendarActions.loaded({
      "2026-11-27": _free(),
      "2026-11-28": _free(),
    });
    expect(store.state.calendarState.days.keys,
        contains(UtcDateTime(2026, 11, 28)));
  });
}
