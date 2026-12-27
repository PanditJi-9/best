import 'dart:convert';

import 'package:best_domain/best_domain.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';

/// What a reading goal counts.
enum GoalPeriod { daily, weekly }

/// How a reading goal is measured.
enum GoalMetric { minutes, pages }

/// One active goal: daily or weekly, minutes or pages.
class ReadingGoal {
  const ReadingGoal({
    this.period = GoalPeriod.daily,
    this.metric = GoalMetric.minutes,
    this.target = 30,
  });

  final GoalPeriod period;
  final GoalMetric metric;
  final int target;

  ReadingGoal copyWith({
    GoalPeriod? period,
    GoalMetric? metric,
    int? target,
  }) => ReadingGoal(
    period: period ?? this.period,
    metric: metric ?? this.metric,
    target: target ?? this.target,
  );

  Map<String, Object> toJson() => {
    'period': period.name,
    'metric': metric.name,
    'target': target,
  };

  static GoalPeriod _periodFrom(Object? raw) {
    for (final value in GoalPeriod.values) {
      if (value.name == raw) return value;
    }
    return GoalPeriod.daily;
  }

  static GoalMetric _metricFrom(Object? raw) {
    for (final value in GoalMetric.values) {
      if (value.name == raw) return value;
    }
    return GoalMetric.minutes;
  }

  static ReadingGoal? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final target = (raw['target'] as num?)?.toInt() ?? 30;
    return ReadingGoal(
      period: _periodFrom(raw['period']),
      metric: _metricFrom(raw['metric']),
      target: target.clamp(1, 100000).toInt(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ReadingGoal &&
      other.period == period &&
      other.metric == metric &&
      other.target == target;

  @override
  int get hashCode => Object.hash(period, metric, target);
}

/// Persists the active goal in the local preferences store. `null` means the
/// reader has not set a goal yet.
class ReadingGoalController extends Notifier<ReadingGoal?> {
  static const String _key = 'reading_goal_v1';

  @override
  ReadingGoal? build() {
    final raw = ref.watch(preferencesProvider)?.getString(_key);
    if (raw == null || raw.isEmpty) return null;
    try {
      return ReadingGoal.fromJson(jsonDecode(raw));
    } catch (_) {
      // A corrupt goal is disposable; the reader can set it again.
      return null;
    }
  }

  Future<void> save(ReadingGoal goal) async {
    final clean = goal.copyWith(target: goal.target.clamp(1, 100000).toInt());
    state = clean;
    final preferences = ref.read(preferencesProvider);
    if (preferences != null) {
      await preferences.setString(_key, jsonEncode(clean.toJson()));
    }
  }

  Future<void> clear() async {
    state = null;
    final preferences = ref.read(preferencesProvider);
    if (preferences != null) await preferences.remove(_key);
  }
}

final NotifierProvider<ReadingGoalController, ReadingGoal?>
readingGoalProvider = NotifierProvider<ReadingGoalController, ReadingGoal?>(
  ReadingGoalController.new,
);

/// The evaluated progress of [goal] for the current day or calendar week.
class GoalProgress {
  const GoalProgress({
    required this.goal,
    required this.current,
    required this.startDay,
    required this.endDay,
  });

  final ReadingGoal goal;
  final int current;
  final String startDay;
  final String endDay;

  int get target => goal.target;

  double get fraction {
    if (target <= 0) return 0;
    return (current / target).clamp(0.0, 1.0).toDouble();
  }

  bool get achieved => target > 0 && current >= target;

  int get remaining => target > current ? target - current : 0;
}

/// Sums activity inside the goal's period. Weekly goals use the calendar week
/// starting Monday, in the device's local timezone, the same day keys the
/// activity log already stores.
GoalProgress evaluateGoal(
  ReadingGoal goal,
  Iterable<DailyActivity> activity,
  DateTime now,
) {
  final today = DateTime(now.year, now.month, now.day);
  final DateTime start;
  final DateTime end;
  if (goal.period == GoalPeriod.daily) {
    start = today;
    end = today;
  } else {
    start = today.subtract(Duration(days: today.weekday - 1));
    end = start.add(const Duration(days: 6));
  }
  final startKey = ReadingStats.dayKey(start);
  final endKey = ReadingStats.dayKey(end);
  var total = 0;
  for (final day in activity) {
    if (day.day.compareTo(startKey) < 0 || day.day.compareTo(endKey) > 0) {
      continue;
    }
    total += goal.metric == GoalMetric.minutes ? day.minutes : day.pages;
  }
  return GoalProgress(
    goal: goal,
    current: total,
    startDay: startKey,
    endDay: endKey,
  );
}
