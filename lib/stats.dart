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

/// Pure calculations on top of the data the register already gives us:
/// grade trends, absence budgets and upcoming exams.
///
/// Everything here is deliberately free of Flutter and of the redux store so
/// that it can be unit tested. Grades are integers scaled by 100 throughout the
/// app (850 means 8.5), and that convention is kept here.
library;

import 'package:dr/i18n.dart';
import 'dart:math' as math;

import 'package:dr/app_state.dart';
import 'package:dr/data.dart';
import 'package:dr/hidden_entries.dart';
import 'package:dr/reminder_kind.dart';
import 'package:dr/reminder_links.dart' show linkKeyIn, reminderTextOf;
import 'package:dr/utc_date_time.dart';
import 'package:dr/util.dart' show toMonday;

/// A grade that actually counts towards an average.
bool countsTowardsAverage(GradeAll grade) =>
    !grade.cancelled && grade.grade != null && grade.weightPercentage > 0;

class GradeStats {
  GradeStats._();

  /// The weighted average of [grades], scaled by 100, or null if nothing counts.
  static double? weightedAverage(Iterable<GradeAll> grades) {
    var sum = 0, weight = 0;
    for (final grade in grades.where(countsTowardsAverage)) {
      sum += grade.grade! * grade.weightPercentage;
      weight += grade.weightPercentage;
    }
    if (weight == 0) return null;
    return sum / weight;
  }

  /// A subject's average the way the grades page shows it, and the original
  /// app worked it out: weighted, then rounded to two decimals.
  static double? subjectAverage(Iterable<GradeAll> grades) =>
      weightedAverage(grades)?.roundToDouble();

  /// The "Gesamtschnitt" of the grades page, worked out like the original app:
  /// the plain mean of the (rounded) subject averages, leaving out the
  /// subjects excluded in the settings. Every subject counts the same, however
  /// many grades it has — unlike [weightedAverage] over all grades at once.
  ///
  /// Scaled by 100, or null when no subject has an average yet.
  static double? overallAverage(
    Iterable<Subject> subjects,
    Semester semester, {
    Iterable<String> ignored = const [],
  }) {
    final skip = {for (final name in ignored) name.toLowerCase()};
    var sum = 0, n = 0;
    for (final subject in subjects) {
      if (skip.contains(subject.name.toLowerCase())) continue;
      final average = subject.average(semester);
      if (average == null) continue;
      sum += average;
      n++;
    }
    return n == 0 ? null : sum / n;
  }

  /// The average per grade type ("Schularbeit", "Test", ...), scaled by 100.
  static Map<String, double> averageByType(Iterable<GradeAll> grades) {
    final byType = <String, List<GradeAll>>{};
    for (final grade in grades.where(countsTowardsAverage)) {
      byType.putIfAbsent(grade.type, () => []).add(grade);
    }
    return {
      for (final entry in byType.entries)
        if (weightedAverage(entry.value) != null)
          entry.key: weightedAverage(entry.value)!,
    };
  }

  /// How the average developed: one point per grade, in chronological order,
  /// each holding the average of everything up to and including that grade.
  ///
  /// This is what makes a trend visible — a single average hides whether things
  /// are getting better or worse.
  static List<AveragePoint> runningAverage(Iterable<GradeAll> grades) {
    final sorted = grades.where(countsTowardsAverage).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    final points = <AveragePoint>[];
    var sum = 0, weight = 0;
    for (final grade in sorted) {
      sum += grade.grade! * grade.weightPercentage;
      weight += grade.weightPercentage;
      points.add(AveragePoint(date: grade.date, average: sum / weight));
    }
    return points;
  }

  /// Least squares slope of the grades over time, in grade points per 30 days.
  ///
  /// Positive means improving. Null if there are fewer than two grades or they
  /// all fall on the same day (no slope is defined then).
  static double? trendPerMonth(Iterable<GradeAll> grades) {
    final sorted = grades.where(countsTowardsAverage).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    if (sorted.length < 2) return null;

    final firstDay = sorted.first.date.millisecondsSinceEpoch / 86400000.0;
    var sumX = 0.0, sumY = 0.0, sumXy = 0.0, sumXx = 0.0, n = 0.0;
    for (final grade in sorted) {
      final x = grade.date.millisecondsSinceEpoch / 86400000.0 - firstDay;
      final y = grade.grade! / 100.0;
      final w = grade.weightPercentage.toDouble();
      sumX += w * x;
      sumY += w * y;
      sumXy += w * x * y;
      sumXx += w * x * x;
      n += w;
    }
    final denominator = n * sumXx - sumX * sumX;
    if (denominator.abs() < 1e-9) return null;
    return (n * sumXy - sumX * sumY) / denominator * 30;
  }

  /// The grade needed on the next assessment to reach [target].
  ///
  /// [target] and the result are scaled by 100, [newWeightPercentage] is the
  /// weight the upcoming grade will have. Returns null if the existing grades
  /// carry no weight. The result may be outside 1..10, which is exactly the
  /// useful answer: it means the target is out of reach (or already secured).
  static double? requiredGradeForTarget({
    required Iterable<GradeAll> grades,
    required double target,
    int newWeightPercentage = 100,
  }) {
    if (newWeightPercentage <= 0) return null;
    var sum = 0, weight = 0;
    for (final grade in grades.where(countsTowardsAverage)) {
      sum += grade.grade! * grade.weightPercentage;
      weight += grade.weightPercentage;
    }
    if (weight == 0) return null;
    final total = weight + newWeightPercentage;
    return (target * total - sum) / newWeightPercentage;
  }

  /// What [count] more grades, each weighted [newWeightPercentage], need to
  /// bring the average to [target] (#12).
  ///
  /// Without a [count] the plan takes as few grades as it can — the smallest
  /// number (up to [maxCount]) with which the target is still reachable. That
  /// answers the question better than "you need a 13".
  ///
  /// Grades, [target] and the result are scaled by 100. Null when the existing
  /// grades carry no weight.
  static GradePlan? planForTarget({
    required Iterable<GradeAll> grades,
    required double target,
    int newWeightPercentage = 100,
    int? count,
    int maxCount = 8,
  }) {
    if (newWeightPercentage <= 0) return null;
    var sum = 0, weight = 0;
    for (final grade in grades.where(countsTowardsAverage)) {
      sum += grade.grade! * grade.weightPercentage;
      weight += grade.weightPercentage;
    }
    if (weight == 0) return null;

    double neededAverage(int n) =>
        (target * (weight + n * newWeightPercentage) - sum) /
        (n * newWeightPercentage);

    var n = count ?? 1;
    if (count == null) {
      while (n < maxCount && neededAverage(n) > _bestGrade) {
        n++;
      }
    }
    final average = neededAverage(n);
    return GradePlan(
      count: n,
      average: average,
      grades: average > _bestGrade || average <= _worstGrade
          ? const []
          : _combination(n, average),
    );
  }

  static const _bestGrade = bestGrade;
  static const _worstGrade = lowestGrade;

  /// [n] grades in quarter steps that together reach [average]: as many tens
  /// as needed and the rest in one grade — "10, 10 and an 8" is easier to
  /// picture than "three times 9.33".
  static List<int> _combination(int n, double average) {
    // Quarter steps, rounded up so the combination never falls short.
    var remaining = ((average * n) / 25 - 1e-9).ceil() * 25;
    final result = <int>[];
    for (var left = n; left > 0; left--) {
      final grade = math.max(
        _worstGrade,
        math.min(_bestGrade, remaining - _worstGrade * (left - 1)),
      );
      result.add(grade);
      remaining -= grade;
    }
    return result;
  }

  /// The average if the next grade were [grade] with [newWeightPercentage].
  static double? averageWith({
    required Iterable<GradeAll> grades,
    required double grade,
    int newWeightPercentage = 100,
  }) {
    var sum = 0, weight = 0;
    for (final g in grades.where(countsTowardsAverage)) {
      sum += g.grade! * g.weightPercentage;
      weight += g.weightPercentage;
    }
    final total = weight + newWeightPercentage;
    if (total == 0) return null;
    return (sum + grade * newWeightPercentage) / total;
  }

  /// Best and worst grade, and how far the grades spread.
  static GradeSpread? spread(Iterable<GradeAll> grades) {
    final counting = grades.where(countsTowardsAverage).toList();
    if (counting.isEmpty) return null;
    var best = counting.first.grade!, worst = counting.first.grade!;
    for (final grade in counting) {
      best = math.max(best, grade.grade!);
      worst = math.min(worst, grade.grade!);
    }
    final average = weightedAverage(counting)!;
    var varianceSum = 0.0, weight = 0.0;
    for (final grade in counting) {
      final d = grade.grade! - average;
      varianceSum += d * d * grade.weightPercentage;
      weight += grade.weightPercentage;
    }
    return GradeSpread(
      best: best.toDouble(),
      worst: worst.toDouble(),
      average: average,
      standardDeviation: weight == 0 ? 0 : math.sqrt(varianceSum / weight),
    );
  }

  /// Compares the first half of the grades with the second half.
  ///
  /// Returns the difference (second minus first) in grade points, or null when
  /// there are too few grades for the comparison to say anything.
  static double? improvement(Iterable<GradeAll> grades) {
    final sorted = grades.where(countsTowardsAverage).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    if (sorted.length < 4) return null;
    final half = sorted.length ~/ 2;
    final first = weightedAverage(sorted.take(half));
    final second = weightedAverage(sorted.skip(half));
    if (first == null || second == null) return null;
    return (second - first) / 100;
  }
}

/// How to get to a target average, see [GradeStats.planForTarget].
class GradePlan {
  const GradePlan({
    required this.count,
    required this.average,
    required this.grades,
  });

  /// How many more grades the plan counts on.
  final int count;

  /// The average those grades need, scaled by 100. Above 1000 the target is
  /// out of reach with [count] grades; 400 or less means it is safe anyway,
  /// since no grade is lower than a 4.
  final double average;

  /// One way to get there, best grade first, each scaled by 100. Empty when
  /// the target is out of reach or already safe.
  final List<int> grades;

  bool get reachable => average <= bestGrade;
  bool get alreadySafe => average <= lowestGrade;
}

/// The best grade there is, scaled by 100.
const bestGrade = 1000;

/// The lowest grade there is, scaled by 100: a 4, nothing below.
const lowestGrade = 400;

class AveragePoint {
  const AveragePoint({required this.date, required this.average});

  final UtcDateTime date;

  /// Scaled by 100, like everywhere else in the app.
  final double average;
}

class GradeSpread {
  const GradeSpread({
    required this.best,
    required this.worst,
    required this.average,
    required this.standardDeviation,
  });

  /// All scaled by 100.
  final double best, worst, average, standardDeviation;
}

class AbsenceStats {
  AbsenceStats._();

  /// The share of missed lessons the register reports, as a percentage.
  ///
  /// The server sends this as a string (e.g. "12,5" or "12.5"), so it is parsed
  /// leniently. Returns null when it is missing or unparseable.
  static double? missedPercentage(AbsenceStatistic? statistic) {
    final raw = statistic?.percentage;
    if (raw == null) return null;
    return double.tryParse(raw.replaceAll(",", ".").replaceAll("%", "").trim());
  }

  /// Whether the student should be warned about their absence rate.
  static bool shouldWarn({
    required AbsenceStatistic? statistic,
    required double thresholdPercentage,
  }) {
    final percentage = missedPercentage(statistic);
    if (percentage == null) return false;
    return percentage >= thresholdPercentage;
  }

  /// The number of absences that are still waiting for a justification.
  static int notYetJustifiedCount(Iterable<AbsenceGroup> absences) => absences
      .where((a) => a.justified == AbsenceJustified.notYetJustified)
      .length;

  /// A full lesson is 50 minutes; late arrivals and early leaves are counted in
  /// minutes and add up to further hours.
  static const minutesPerLesson = 50;

  /// How many lessons were missed in total, late arrivals included.
  static double missedLessons(Iterable<AbsenceGroup> absences) {
    var total = 0.0;
    for (final group in absences) {
      for (final absence in group.absences) {
        total += absence.minutes == minutesPerLesson
            ? 1
            : (absence.minutesCameTooLate + absence.minutesLeftTooEarly) /
                minutesPerLesson;
      }
    }
    return total;
  }

  /// How many lessons there are in the year, worked back from the percentage.
  ///
  /// The register reports the share of missed lessons but never the total, so
  /// the total is inferred: if 12 lessons are 2.5 %, the year has 480. That is
  /// exact when the server rounds the percentage generously and a good estimate
  /// otherwise — good enough to answer "how much more can I miss".
  static double? estimatedTotalLessons({
    required AbsenceStatistic? statistic,
    required Iterable<AbsenceGroup> absences,
  }) {
    final percentage = missedPercentage(statistic);
    if (percentage == null || percentage <= 0) return null;
    final missed = missedLessons(absences);
    if (missed <= 0) return null;
    return missed / (percentage / 100);
  }

  /// What is left of the allowance before [limitPercentage] is reached.
  static AbsenceBudget? budget({
    required AbsenceStatistic? statistic,
    required Iterable<AbsenceGroup> absences,
    required double limitPercentage,
  }) {
    final total =
        estimatedTotalLessons(statistic: statistic, absences: absences);
    if (total == null) return null;
    final missed = missedLessons(absences);
    final allowed = total * limitPercentage / 100;
    return AbsenceBudget(
      missedLessons: missed,
      estimatedTotalLessons: total,
      allowedLessons: allowed,
      limitPercentage: limitPercentage,
      percentage: missedPercentage(statistic) ?? 0,
    );
  }

  /// Missed lessons per weekday (`DateTime.monday` … `DateTime.sunday`).
  static Map<int, int> missedByWeekday(Iterable<AbsenceGroup> absences) {
    final result = <int, int>{};
    for (final group in absences) {
      for (final absence in group.absences) {
        result.update(absence.date.weekday, (v) => v + 1, ifAbsent: () => 1);
      }
    }
    return result;
  }

  /// Missed lessons per lesson of the day — the 1st, the 2nd and so on.
  ///
  /// This is the answer to "which lesson do I miss most", and the one people
  /// are usually surprised by.
  static Map<int, int> missedByLesson(Iterable<AbsenceGroup> absences) {
    final result = <int, int>{};
    for (final group in absences) {
      for (final absence in group.absences) {
        result.update(absence.hour, (v) => v + 1, ifAbsent: () => 1);
      }
    }
    return result;
  }

  /// Missed lessons per calendar month, keyed `yyyy-MM`.
  static Map<String, int> missedByMonth(Iterable<AbsenceGroup> absences) {
    final result = <String, int>{};
    for (final group in absences) {
      for (final absence in group.absences) {
        final key = "${absence.date.year}-"
            "${absence.date.month.toString().padLeft(2, "0")}";
        result.update(key, (v) => v + 1, ifAbsent: () => 1);
      }
    }
    return result;
  }

  /// Missed lessons per subject.
  ///
  /// Needs the calendar to say which subject a given date and hour was, so the
  /// result only covers the weeks that have been fetched. The second value of
  /// each entry is how many of the missed lessons could not be matched.
  static SubjectAbsences missedBySubject({
    required Iterable<AbsenceGroup> absences,
    required CalendarState calendar,
  }) {
    final subjectOfLesson = <String, String>{};
    for (final day in calendar.days.values) {
      final date = "${day.date.year}-${day.date.month}-${day.date.day}";
      for (final hour in day.hours) {
        for (var h = hour.fromHour; h <= hour.toHour; h++) {
          subjectOfLesson["$date/$h"] = hour.subject;
        }
      }
    }

    final result = <String, int>{};
    var unknown = 0;
    for (final group in absences) {
      for (final absence in group.absences) {
        final key = "${absence.date.year}-${absence.date.month}-"
            "${absence.date.day}/${absence.hour}";
        final subject = subjectOfLesson[key];
        if (subject == null) {
          unknown++;
        } else {
          result.update(subject, (v) => v + 1, ifAbsent: () => 1);
        }
      }
    }
    return SubjectAbsences(bySubject: result, unmatched: unknown);
  }

  /// Lessons in a normal school week as the calendar shows them: for each
  /// weekday the number of lessons it has most often, added up. Null when the
  /// calendar has no lessons at all.
  ///
  /// The most common count rather than the fullest or an average week, so a
  /// week with holidays or a school trip does not skew it.
  static int? weeklyLessonsFromCalendar(CalendarState calendar) {
    final typical = LessonCensus.typicalDays(calendar.days.values);
    if (typical.isEmpty) return null;
    return typical.values.fold<int>(0, (sum, day) => sum + day.lessons);
  }

  /// The share [count] makes up of [total], as a percentage.
  static double share(int count, int total) =>
      total <= 0 ? 0 : count * 100 / total;

  /// Every lesson the student came late to.
  static List<LateArrival> lateArrivals(Iterable<AbsenceGroup> absences) {
    final result = <LateArrival>[];
    for (final group in absences) {
      for (final absence in group.absences) {
        if (absence.minutesCameTooLate <= 0) continue;
        result.add(LateArrival(
          date: absence.date,
          hour: absence.hour,
          minutes: absence.minutesCameTooLate,
        ));
      }
    }
    return result..sort((a, b) => b.date.compareTo(a.date));
  }

  /// Every lesson the student left before the end.
  static List<LateArrival> earlyLeaves(Iterable<AbsenceGroup> absences) {
    final result = <LateArrival>[];
    for (final group in absences) {
      for (final absence in group.absences) {
        if (absence.minutesLeftTooEarly <= 0) continue;
        result.add(LateArrival(
          date: absence.date,
          hour: absence.hour,
          minutes: absence.minutesLeftTooEarly,
        ));
      }
    }
    return result..sort((a, b) => b.date.compareTo(a.date));
  }

  /// Late arrivals collected per day, most recent first.
  static List<LateArrivalDay> lateArrivalsByDay(
      Iterable<AbsenceGroup> absences) {
    final byDay = <UtcDateTime, List<LateArrival>>{};
    for (final arrival in lateArrivals(absences)) {
      final day =
          UtcDateTime(arrival.date.year, arrival.date.month, arrival.date.day);
      byDay.putIfAbsent(day, () => []).add(arrival);
    }
    final days = byDay.entries
        .map((e) => LateArrivalDay(
              date: e.key,
              minutes: e.value.fold<int>(0, (sum, a) => sum + a.minutes),
              lessons: e.value.length,
            ))
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    return days;
  }

  /// Missed lessons per subject, set against how much of that subject there is.
  ///
  /// Ten missed lessons of a subject taught ten times a week is one week of it;
  /// so is one missed lesson of a subject taught once. Comparing the raw counts
  /// makes the big subject look like the problem when it is only the biggest.
  static List<SubjectAbsenceLoad> subjectLoad({
    required Iterable<AbsenceGroup> absences,
    required CalendarState calendar,
    required UtcDateTime now,
    Iterable<UtcDateTime>? schoolDays,
  }) {
    final census = LessonCensus.of(calendar, now: now, schoolDays: schoolDays);
    final missed =
        missedBySubject(absences: absences, calendar: calendar).bySubject;

    final result = <SubjectAbsenceLoad>[];
    for (final entry in missed.entries) {
      result.add(SubjectAbsenceLoad(
        subject: entry.key,
        missedLessons: entry.value,
        lessonsPerWeek: census.lessonsPerWeekOf(entry.key),
        totalLessons: census.totalOf(entry.key),
      ));
    }
    result.sort((a, b) => b.weeksMissed.compareTo(a.weeksMissed));
    return result;
  }

  /// What is left of the allowance, measured against the whole school year.
  ///
  /// Unlike [budget] this does not work the year's size back out of the
  /// register's percentage — it counts the lessons in the calendar, which is
  /// fetched in full on login. That matters early in the year: missing the
  /// first day is 100 % of what has happened so far but a rounding error of
  /// the year.
  static YearAbsenceBudget? yearBudget({
    required Iterable<AbsenceGroup> absences,
    required CalendarState calendar,
    required UtcDateTime now,
    required double limitPercentage,
    Iterable<UtcDateTime>? schoolDays,
  }) {
    final census = LessonCensus.of(calendar, now: now, schoolDays: schoolDays);
    if (census.total <= 0) return null;
    return YearAbsenceBudget(
      missedLessons: missedLessons(absences),
      census: census,
      limitPercentage: limitPercentage,
    );
  }
}

/// One lesson the student was late to, or left early from.
class LateArrival {
  const LateArrival({
    required this.date,
    required this.hour,
    required this.minutes,
  });

  final UtcDateTime date;
  final int hour;
  final int minutes;
}

/// All the late arrivals of one day.
class LateArrivalDay {
  const LateArrivalDay({
    required this.date,
    required this.minutes,
    required this.lessons,
  });

  final UtcDateTime date;
  final int minutes;
  final int lessons;
}

class SubjectAbsenceLoad {
  const SubjectAbsenceLoad({
    required this.subject,
    required this.missedLessons,
    required this.lessonsPerWeek,
    required this.totalLessons,
  });

  final String subject;
  final int missedLessons;

  /// How often this subject is taught in an average week.
  final double lessonsPerWeek;

  /// How many lessons of it the year holds in total.
  final int totalLessons;

  /// The missed lessons expressed in weeks of this subject — the figure that
  /// compares fairly across subjects of different sizes.
  double get weeksMissed =>
      lessonsPerWeek <= 0 ? 0 : missedLessons / lessonsPerWeek;

  /// The share of this subject's lessons that was missed.
  double get percentage =>
      totalLessons <= 0 ? 0 : missedLessons * 100 / totalLessons;
}

/// How many lessons the school year has, in total and so far.
///
/// With the school days of the year known (the school calendar), every one of
/// them counts: with its lessons from the calendar, or — for a day the
/// calendar has not loaded (yet) — with what that weekday usually has. Days
/// the calendar shows lessons on that are holidays in the school calendar do
/// not count.
///
/// Without them only the calendar is counted, and a day it has never seen
/// contributes nothing, so the numbers are a floor rather than a guess.
class LessonCensus {
  const LessonCensus({
    required this.total,
    required this.elapsed,
    required this.weeks,
    required this.perSubject,
    this.schoolDays,
  });

  /// Lessons in the whole school year.
  final int total;

  /// Lessons up to and including today.
  final int elapsed;

  /// How many weeks of school there are. Not necessarily whole: with the
  /// school calendar this is its days of school divided by five.
  final double weeks;

  /// Lessons per subject across the year.
  final Map<String, int> perSubject;

  /// The days of school counted, when the school calendar was used.
  final int? schoolDays;

  int get remaining => total - elapsed;

  int totalOf(String subject) => perSubject[subject] ?? 0;

  double lessonsPerWeekOf(String subject) =>
      weeks <= 0 ? 0 : totalOf(subject) / weeks;

  /// Lessons in an average school week.
  double get lessonsPerWeek => weeks <= 0 ? 0 : total / weeks;

  /// Lessons on an average school day, for turning hours into days.
  double get lessonsPerDay => lessonsPerWeek / 5;

  static int _lessonsOf(CalendarDay day) =>
      day.hours.fold<int>(0, (sum, hour) => sum + hour.length);

  static UtcDateTime _dayOf(UtcDateTime date) =>
      UtcDateTime(date.year, date.month, date.day);

  /// For each weekday (Monday = 1) the day that shows what it normally looks
  /// like: among the days with lessons, those with the most common number of
  /// lessons, and of those the latest (timetables change during the year).
  static Map<int, TypicalDay> typicalDays(Iterable<CalendarDay> days) {
    final byWeekday = <int, List<CalendarDay>>{};
    for (final day in days) {
      if (day.date.weekday > DateTime.friday) continue;
      if (_lessonsOf(day) == 0) continue;
      byWeekday.putIfAbsent(day.date.weekday, () => []).add(day);
    }
    final result = <int, TypicalDay>{};
    for (final entry in byWeekday.entries) {
      final frequency = <int, int>{};
      for (final day in entry.value) {
        frequency.update(_lessonsOf(day), (v) => v + 1, ifAbsent: () => 1);
      }
      final mostCommon = frequency.entries.reduce((a, b) =>
          b.value > a.value || (b.value == a.value && b.key > a.key) ? b : a);
      final latest = entry.value
          .where((d) => _lessonsOf(d) == mostCommon.key)
          .reduce((a, b) => b.date.isAfter(a.date) ? b : a);
      final perSubject = <String, int>{};
      for (final hour in latest.hours) {
        perSubject.update(hour.subject, (v) => v + hour.length,
            ifAbsent: () => hour.length);
      }
      result[entry.key] =
          TypicalDay(lessons: mostCommon.key, perSubject: perSubject);
    }
    return result;
  }

  static LessonCensus of(
    CalendarState calendar, {
    required UtcDateTime now,
    Iterable<UtcDateTime>? schoolDays,
  }) {
    final today = _dayOf(now);
    var total = 0, elapsed = 0;
    final perSubject = <String, int>{};

    void count(int lessons, Map<String, int> subjects, UtcDateTime date) {
      total += lessons;
      if (!date.isAfter(today)) elapsed += lessons;
      for (final entry in subjects.entries) {
        perSubject.update(entry.key, (v) => v + entry.value,
            ifAbsent: () => entry.value);
      }
    }

    Map<String, int> subjectsOf(CalendarDay day) {
      final result = <String, int>{};
      for (final hour in day.hours) {
        result.update(hour.subject, (v) => v + hour.length,
            ifAbsent: () => hour.length);
      }
      return result;
    }

    final days = schoolDays?.map(_dayOf).toList();
    if (days != null && days.isNotEmpty) {
      final known = {
        for (final day in calendar.days.values) _dayOf(day.date): day,
      };
      final typical = typicalDays(calendar.days.values);
      for (final date in days) {
        final day = known[date];
        final lessons = day == null ? 0 : _lessonsOf(day);
        // A past day the calendar knows counts as it was, even if empty.
        // Ahead, an empty day most likely just has not been filled in yet.
        if (day != null && (lessons > 0 || !date.isAfter(today))) {
          count(lessons, subjectsOf(day), date);
        } else {
          final usual = typical[date.weekday];
          if (usual != null) count(usual.lessons, usual.perSubject, date);
        }
      }
      return LessonCensus(
        total: total,
        elapsed: elapsed,
        weeks: days.length / 5,
        perSubject: perSubject,
        schoolDays: days.length,
      );
    }

    final mondays = <UtcDateTime>{};
    for (final day in calendar.days.values) {
      final lessons = _lessonsOf(day);
      if (lessons == 0) continue;
      final date = _dayOf(day.date);
      count(lessons, subjectsOf(day), date);
      mondays.add(toMonday(date));
    }
    return LessonCensus(
      total: total,
      elapsed: elapsed,
      weeks: mondays.length.toDouble(),
      perSubject: perSubject,
    );
  }
}

/// What a weekday normally holds, see [LessonCensus.typicalDays].
class TypicalDay {
  const TypicalDay({required this.lessons, required this.perSubject});

  final int lessons;
  final Map<String, int> perSubject;
}

class YearAbsenceBudget {
  const YearAbsenceBudget({
    required this.missedLessons,
    required this.census,
    required this.limitPercentage,
  });

  final double missedLessons;
  final LessonCensus census;
  final double limitPercentage;

  /// How many lessons may be missed in the whole year before the limit.
  double get allowedLessons => census.total * limitPercentage / 100;

  /// How many are left of that. Negative once the limit is passed.
  double get remainingLessons => allowedLessons - missedLessons;

  bool get exceeded => remainingLessons < 0;

  /// The share of the lessons that have happened so far. This is the figure
  /// that reads 100 % when the first day of the year is missed.
  double get percentageSoFar =>
      census.elapsed <= 0 ? 0 : missedLessons * 100 / census.elapsed;

  /// The share of the whole school year.
  double get percentageOfYear =>
      census.total <= 0 ? 0 : missedLessons * 100 / census.total;

  /// What is left, as whole school days.
  double get remainingDays =>
      census.lessonsPerDay <= 0 ? 0 : remainingLessons / census.lessonsPerDay;

  /// What is left, as whole school weeks.
  double get remainingWeeks =>
      census.lessonsPerWeek <= 0 ? 0 : remainingLessons / census.lessonsPerWeek;
}

class AbsenceBudget {
  const AbsenceBudget({
    required this.missedLessons,
    required this.estimatedTotalLessons,
    required this.allowedLessons,
    required this.limitPercentage,
    required this.percentage,
  });

  final double missedLessons;
  final double estimatedTotalLessons;

  /// How many lessons may be missed in total before the limit is reached.
  final double allowedLessons;

  final double limitPercentage;

  /// What the register itself reports, for comparison.
  final double percentage;

  /// How many more lessons are left. Negative once the limit is passed.
  double get remainingLessons => allowedLessons - missedLessons;

  bool get exceeded => remainingLessons < 0;

  /// The same figure spread over [weeks], e.g. "that is 1.5 per week".
  double perWeek(double weeks) => weeks <= 0 ? 0 : remainingLessons / weeks;

  /// The same figure as full school days, given [lessonsPerDay].
  double perDay(double lessonsPerDay) =>
      lessonsPerDay <= 0 ? 0 : remainingLessons / lessonsPerDay;
}

class SubjectAbsences {
  const SubjectAbsences({required this.bySubject, required this.unmatched});

  final Map<String, int> bySubject;

  /// Missed lessons whose subject is unknown because that week of the calendar
  /// has not been loaded.
  final int unmatched;
}

/// How a lesson in the calendar relates to the student's absences.
enum AbsenceMark {
  /// Nothing to show.
  none,

  /// Announced in advance and not yet in the past ("vorentschuldigt").
  announced,

  /// The student was away and the absence is justified.
  justified,

  /// The student was away and it still needs a justification (orange).
  pending,

  /// The student was away and it was not justified (red).
  notJustified,
}

class AbsenceMarks {
  AbsenceMarks._();

  /// Whether [date] at lesson [hour] is covered by an announced absence.
  ///
  /// A range spanning several days starts at `startHour` on the first day and
  /// ends at `endHour` on the last one; the days in between are covered
  /// completely.
  static bool isAnnounced(
    FutureAbsence absence, {
    required UtcDateTime date,
    required int hour,
  }) {
    final day = UtcDateTime(date.year, date.month, date.day);
    final start = UtcDateTime(
        absence.startDate.year, absence.startDate.month, absence.startDate.day);
    final end = UtcDateTime(
        absence.endDate.year, absence.endDate.month, absence.endDate.day);
    if (day.isBefore(start) || day.isAfter(end)) return false;

    final isFirst = !day.isAfter(start);
    final isLast = !day.isBefore(end);
    if (isFirst && isLast) {
      return hour >= absence.startHour && hour <= absence.endHour;
    }
    if (isFirst) return hour >= absence.startHour;
    if (isLast) return hour <= absence.endHour;
    return true;
  }

  /// The mark to show for a single lesson.
  ///
  /// Absences that already happened win over announced ones: once the lesson is
  /// in the past, what actually got recorded is the interesting part.
  static AbsenceMark forHour({
    required UtcDateTime date,
    required int hour,
    required Iterable<AbsenceGroup> absences,
    required Iterable<FutureAbsence> futureAbsences,
  }) {
    final day = UtcDateTime(date.year, date.month, date.day);
    for (final group in absences) {
      for (final absence in group.absences) {
        final absenceDay = UtcDateTime(
            absence.date.year, absence.date.month, absence.date.day);
        if (absenceDay == day && absence.hour == hour) {
          return switch (group.justified) {
            AbsenceJustified.notJustified => AbsenceMark.notJustified,
            AbsenceJustified.notYetJustified => AbsenceMark.pending,
            _ => AbsenceMark.justified,
          };
        }
      }
    }
    for (final future in futureAbsences) {
      if (isAnnounced(future, date: date, hour: hour)) {
        return AbsenceMark.announced;
      }
    }
    return AbsenceMark.none;
  }

  /// The strongest mark across a lesson block spanning [fromHour]..[toHour].
  static AbsenceMark forRange({
    required UtcDateTime date,
    required int fromHour,
    required int toHour,
    required Iterable<AbsenceGroup> absences,
    required Iterable<FutureAbsence> futureAbsences,
  }) {
    var result = AbsenceMark.none;
    for (var hour = fromHour; hour <= toHour; hour++) {
      final mark = forHour(
        date: date,
        hour: hour,
        absences: absences,
        futureAbsences: futureAbsences,
      );
      if (mark.index > result.index) result = mark;
    }
    return result;
  }
}

class ExamCountdown {
  ExamCountdown._();

  /// The exams still ahead, soonest first.
  ///
  /// Reads the dashboard as well as the calendar, because the two are filled at
  /// different times: the dashboard is fetched on every start, the calendar only
  /// once the calendar page asks for a week. Looking at the calendar alone left
  /// the card empty for anyone who had not opened the calendar in this session —
  /// which is what made "Demnächst" appear broken.
  ///
  /// [within] limits how far to look ahead; entries in the past are dropped.
  static List<UpcomingExam> upcoming(
    CalendarState calendar, {
    required UtcDateTime now,
    DashboardState? dashboard,
    Duration within = const Duration(days: 30),
    bool includeHomework = false,
    bool includeExams = true,
    bool includeReminders = true,
    bool includeDone = false,
    bool includeCalendar = false,
  }) {
    final limit = now.add(within);
    // Compare by day: a test at 09:20 today is still "today", and a deadline of
    // 00:00 on the last day of the window must not fall out of it.
    final today = UtcDateTime(now.year, now.month, now.day);
    final lastDay = UtcDateTime(limit.year, limit.month, limit.day);

    final all = Agenda.collect(
      calendar: calendar,
      dashboard: dashboard,
      includeCalendar: includeCalendar,
    );
    final done = _doneIdentities(all);

    return _sortAndDeduplicate(
      all.where((entry) {
        final due = UtcDateTime(
            entry.deadline.year, entry.deadline.month, entry.deadline.day);
        if (due.isBefore(today) || due.isAfter(lastDay)) return false;
        if (!includeDone && done.contains(entry.identity)) return false;
        // Shown inside its entry; on its own it would only repeat the entry.
        if (entry.isNote || entry.isMemo) return false;
        return entry.matches(
          includeExams: includeExams,
          includeHomework: includeHomework,
          includeReminders: includeReminders,
        );
      }),
    );
  }

  /// Which entries the user has ticked off.
  ///
  /// Collected by identity rather than per entry: the same homework arrives
  /// from the dashboard (where it carries the tick) and from the calendar
  /// (where it does not), and one tick should remove both.
  static Set<String> _doneIdentities(Iterable<UpcomingExam> entries) => {
        for (final entry in entries)
          if (entry.done) entry.identity,
      };

  static List<UpcomingExam> _sortAndDeduplicate(Iterable<UpcomingExam> input) {
    final entries = input.toList()
      ..sort((a, b) => a.deadline.compareTo(b.deadline));
    // The same entry shows up once per lesson of the day, and again in both the
    // dashboard and the calendar.
    final seen = <String>{};
    return entries.where((e) => seen.add(e.identity)).toList();
  }
}

/// Everything the register has to say about a given day, from both sources.
class Agenda {
  Agenda._();

  /// Every homework and exam entry the app currently knows about.
  ///
  /// [includeCalendar] is off for the dashboard cards: the calendar reports the
  /// same entries a second time, which the homework tab is already showing, so
  /// counting it there would only produce duplicates. Search and the statistics
  /// do want everything and switch it on.
  ///
  /// Duplicates are still possible within one source — an entry appears once
  /// per lesson of the day — so [ExamCountdown._sortAndDeduplicate] and
  /// [forDay] remove them.
  static List<UpcomingExam> collect({
    required CalendarState calendar,
    DashboardState? dashboard,
    bool includeCalendar = true,
  }) {
    final entries = <UpcomingExam>[];
    // Entries hidden for oneself count nowhere (hidden_entries.dart).
    final hidden = HiddenEntries.of(dashboard);

    for (final day in includeCalendar
        ? calendar.days.values
        : const Iterable<CalendarDay>.empty()) {
      for (final hour in day.hours) {
        for (final exam in hour.homeworkExams) {
          if (hidden.hidesExam(exam)) continue;
          entries.add(
            UpcomingExam(
              name: exam.name,
              subject: hour.subject,
              typeName: exam.typeName,
              deadline: exam.deadline,
              // The register marks plain homework with `homework != 0`;
              // everything else is an assessment of some kind.
              isExam: !exam.homework,
              warning: exam.warning,
            ),
          );
        }
      }
    }

    for (final day in dashboard?.allDays ?? const <Day>[]) {
      for (final homework in day.homework) {
        if (homework.deleted) continue;
        if (isHideMarker(homework) || hidden.hides(homework)) continue;
        // Grades and observations are results, not something that is coming up.
        if (homework.type == HomeworkType.grade ||
            homework.type == HomeworkType.observation) {
          continue;
        }
        // `warning` is the dashboard's own "this is a test" flag (it is set
        // from the same `homework == 0` the calendar uses).
        final isExam =
            homework.warning || homework.type == HomeworkType.gradeGroup;
        // `homework` is the type the register gives the notes the user wrote
        // themselves ("Erinnerung"), as opposed to `lessonHomework`, which the
        // teacher entered.
        // One's own entries come as three kinds (#32): a test entered by
        // oneself counts as a test, a plain reminder counts nowhere.
        final kind = reminderKindOf(homework);
        final ownTest = kind == ReminderKind.test;
        final isReminder = homework.type == HomeworkType.homework && !ownTest;
        entries.add(
          UpcomingExam(
            name: homework.title,
            subject: homework.label ?? "",
            // A reminder linked to an entry carries a tag; it is not text.
            typeName: homework.type == HomeworkType.homework
                ? reminderTextOf(homework.subtitle)
                : homework.subtitle,
            deadline: day.date,
            isExam: ownTest || (isExam && !isReminder),
            isReminder: isReminder,
            isNote: isReminder && linkKeyIn(homework.subtitle) != null,
            isMemo: kind == ReminderKind.memo,
            warning: homework.warning || ownTest,
            done: homework.checkable && homework.checked,
          ),
        );
      }
    }

    return entries;
  }

  /// The entries due on [day], deduplicated and sorted.
  static List<UpcomingExam> forDay({
    required CalendarState calendar,
    DashboardState? dashboard,
    required UtcDateTime day,
    bool includeExams = true,
    bool includeHomework = true,
    bool includeReminders = true,
    bool includeDone = false,
    bool includeCalendar = false,
  }) {
    final wanted = UtcDateTime(day.year, day.month, day.day);
    final all = collect(
      calendar: calendar,
      dashboard: dashboard,
      includeCalendar: includeCalendar,
    );
    final done = ExamCountdown._doneIdentities(all);

    return ExamCountdown._sortAndDeduplicate(
      all.where((entry) {
        final due = UtcDateTime(
            entry.deadline.year, entry.deadline.month, entry.deadline.day);
        if (due != wanted) return false;
        // Plain reminders stay on the register page (#32).
        if (entry.isMemo) return false;
        if (!includeDone && done.contains(entry.identity)) return false;
        return entry.matches(
          includeExams: includeExams,
          includeHomework: includeHomework,
          includeReminders: includeReminders,
        );
      }),
    );
  }

  /// The lessons of [day], in order. Only the calendar knows these, so the list
  /// is empty until the week has been fetched.
  static List<CalendarHour> lessonsOn(CalendarState calendar, UtcDateTime day) {
    final wanted = UtcDateTime(day.year, day.month, day.day);
    for (final calendarDay in calendar.days.values) {
      final date = UtcDateTime(
          calendarDay.date.year, calendarDay.date.month, calendarDay.date.day);
      if (date == wanted) {
        return calendarDay.hours.toList()
          ..sort((a, b) => a.fromHour.compareTo(b.fromHour));
      }
    }
    return const [];
  }
}

class UpcomingExam {
  const UpcomingExam({
    required this.name,
    required this.subject,
    required this.typeName,
    required this.deadline,
    required this.isExam,
    required this.warning,
    this.isReminder = false,
    this.isNote = false,
    this.isMemo = false,
    this.done = false,
  });

  final String name, subject, typeName;
  final UtcDateTime deadline;
  final bool isExam, warning;

  /// A note the user wrote themselves rather than something a teacher entered.
  /// Kept apart from homework so it can be shown even when homework is not.
  final bool isReminder;

  /// A reminder written as a note to a teacher's entry (#10). It is part of
  /// that entry, so it never counts as something coming up of its own.
  final bool isNote;

  /// One's own entry marked as a plain reminder (#32): it shows on the
  /// register page only, smaller, and counts nowhere else.
  final bool isMemo;

  /// Ticked off on the dashboard. Such entries drop out of the cards.
  final bool done;

  bool get isHomework => !isExam && !isReminder;

  /// Whether this entry passes the three switches a card offers.
  bool matches({
    required bool includeExams,
    required bool includeHomework,
    required bool includeReminders,
  }) {
    if (isReminder) return includeReminders;
    return isExam ? includeExams : includeHomework;
  }

  /// What makes two entries the same thing, seen through two different
  /// endpoints. The time of day is left out on purpose: the dashboard dates an
  /// entry at midnight while the calendar dates it at the lesson.
  String get identity => "${name.trim()}|${subject.trim()}|"
      "${deadline.year}-${deadline.month}-${deadline.day}";

  int daysFrom(UtcDateTime now) {
    final today = UtcDateTime(now.year, now.month, now.day);
    final due = UtcDateTime(deadline.year, deadline.month, deadline.day);
    return due.difference(today).inDays;
  }

  String countdownLabel(UtcDateTime now) {
    final days = daysFrom(now);
    if (days <= 0) return tr("Heute");
    if (days == 1) return tr("Morgen");
    if (days < 7) return tr("In {0} Tagen", [days]);
    if (days < 14) return tr("Nächste Woche");
    return tr("In {0} Wochen", [(days / 7).floor()]);
  }
}

/// The week's homework at a glance (16): how many of the entries that can be
/// ticked off are ticked.
class WeekProgress {
  const WeekProgress({required this.done, required this.total});

  final int done, total;

  double get share => total == 0 ? 0 : done / total;

  /// For the week (Monday to Sunday) that holds [now]; null when nothing in
  /// it can be ticked off.
  static WeekProgress? of(DashboardState dashboard, UtcDateTime now) {
    final monday = toMonday(UtcDateTime(now.year, now.month, now.day));
    final nextMonday = monday.add(const Duration(days: 7));
    var done = 0, total = 0;
    final hidden = HiddenEntries.of(dashboard);
    for (final day in dashboard.allDays ?? const <Day>[]) {
      final date = UtcDateTime(day.date.year, day.date.month, day.date.day);
      if (date.isBefore(monday) || !date.isBefore(nextMonday)) continue;
      for (final entry in day.homework) {
        if (entry.deleted || !entry.checkable) continue;
        if (isHideMarker(entry) || hidden.hides(entry)) continue;
        // Reminders and one's own tests are not homework to tick off (#32).
        if (reminderKindOf(entry) != ReminderKind.homework) continue;
        total++;
        if (entry.checked) done++;
      }
    }
    return total == 0 ? null : WeekProgress(done: done, total: total);
  }
}

/// Weeks with many tests (17).
class ExamDensity {
  ExamDensity._();

  /// From this many tests on, a week is worth a warning.
  static const threshold = 3;

  /// The number of tests per week (by its Monday), from this week on, for
  /// the weeks with at least [minimum]. From one source only — the dashboard
  /// and the calendar name the same test differently, so mixing them would
  /// count it twice.
  static Map<UtcDateTime, int> perWeek({
    required CalendarState calendar,
    DashboardState? dashboard,
    required UtcDateTime now,
    int minimum = threshold,
  }) {
    final thisMonday = toMonday(UtcDateTime(now.year, now.month, now.day));
    final seen = <String>{};
    final counts = <UtcDateTime, int>{};
    for (final entry in Agenda.collect(
      calendar: dashboard == null ? calendar : CalendarState(),
      dashboard: dashboard,
      includeCalendar: dashboard == null,
    )) {
      // `warning` (homework == 0) rather than `isExam`: a homework entered by
      // the teacher is a "gradeGroup" too.
      if (!entry.warning || entry.isReminder) continue;
      if (!seen.add(entry.identity)) continue;
      final monday = toMonday(UtcDateTime(
          entry.deadline.year, entry.deadline.month, entry.deadline.day));
      if (monday.isBefore(thisMonday)) continue;
      counts.update(monday, (v) => v + 1, ifAbsent: () => 1);
    }
    counts.removeWhere((_, count) => count < minimum);
    return counts;
  }

  /// The ISO week number of [date], for "KW 49".
  static int weekNumber(UtcDateTime date) {
    final thursday = date.add(Duration(days: 4 - date.weekday));
    final firstOfYear = UtcDateTime(thursday.year, 1, 1);
    return thursday.difference(firstOfYear).inDays ~/ 7 + 1;
  }
}

/// The grade a subject is heading for on the report card (8).
class ReportForecast {
  const ReportForecast({
    required this.subject,
    required this.average,
    required this.grade,
    required this.close,
  });

  final String subject;

  /// Scaled by 100, like every grade in the app.
  final double average;

  /// The whole grade the average rounds to.
  final int grade;

  /// Within a tenth of the line between two grades: a single test can still
  /// tip it either way.
  final bool close;

  bool get failing => grade < 6;

  static ReportForecast forAverage(String subject, double average) {
    final value = average / 100;
    final grade = value.round();
    final fraction = value - value.floor();
    return ReportForecast(
      subject: subject,
      average: average,
      grade: grade,
      close: (fraction - 0.5).abs() <= 0.1,
    );
  }

  /// One per subject with grades in [semester], best first.
  static List<ReportForecast> forSubjects(
      Iterable<Subject> subjects, Semester semester) {
    return [
      for (final subject in subjects)
        if (GradeStats.subjectAverage(
                subject.basicGrades(semester) ?? const <GradeAll>[])
            case final average?)
          forAverage(subject.name, average),
    ]..sort((a, b) => b.average.compareTo(a.average));
  }
}
