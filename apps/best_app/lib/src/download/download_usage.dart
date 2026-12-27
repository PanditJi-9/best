import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';

/// Persisted byte ledger for M47. Each entry belongs to one day and one source,
/// so the data-usage sheet can compare this month with the previous one without
/// asking a source or counting the same page twice.
const String downloadUsagePrefsKey = 'downloads_usage_ledger_v1';

/// Days kept in the ledger. Older rows are pruned on write.
const int downloadUsageRetentionDays = 400;

String downloadDayKey(DateTime time) =>
    '${time.year.toString().padLeft(4, '0')}-'
    '${time.month.toString().padLeft(2, '0')}-'
    '${time.day.toString().padLeft(2, '0')}';

String downloadMonthKey(DateTime time) =>
    '${time.year.toString().padLeft(4, '0')}-'
    '${time.month.toString().padLeft(2, '0')}';

Map<String, Map<String, int>> parseDownloadUsage(String? raw) {
  if (raw == null || raw.isEmpty) return const <String, Map<String, int>>{};
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return const <String, Map<String, int>>{};
    final days = <String, Map<String, int>>{};
    decoded.forEach((day, value) {
      if (day is! String || value is! Map) return;
      if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(day)) return;
      final sources = <String, int>{};
      value.forEach((source, bytes) {
        if (source is! String || source.isEmpty) return;
        if (bytes is! int || bytes <= 0) return;
        sources[source] = bytes;
      });
      if (sources.isNotEmpty) days[day] = sources;
    });
    return days;
  } catch (_) {
    // A corrupt ledger is set aside instead of blocking Downloads.
    return const <String, Map<String, int>>{};
  }
}

String encodeDownloadUsage(Map<String, Map<String, int>> usage) =>
    jsonEncode(usage);

Map<String, Map<String, int>> pruneDownloadUsage(
  Map<String, Map<String, int>> usage,
  DateTime now,
) {
  final cutoff = downloadDayKey(
    DateTime(now.year, now.month, now.day)
        .subtract(const Duration(days: downloadUsageRetentionDays)),
  );
  final keep = <String, Map<String, int>>{};
  usage.forEach((day, sources) {
    if (day.compareTo(cutoff) < 0 || sources.isEmpty) return;
    keep[day] = Map<String, int>.from(sources);
  });
  return keep;
}

class DownloadSourceUsage {
  const DownloadSourceUsage({
    required this.sourceId,
    required this.todayBytes,
    required this.monthBytes,
  });

  final String sourceId;
  final int todayBytes;
  final int monthBytes;
}

class DownloadDayUsage {
  const DownloadDayUsage({required this.day, required this.bytes});

  final String day;
  final int bytes;
}

class DownloadUsageSummary {
  const DownloadUsageSummary({
    required this.todayBytes,
    required this.monthBytes,
    required this.lastMonthBytes,
    required this.totalBytes,
    required this.sources,
    required this.recentDays,
  });

  final int todayBytes;
  final int monthBytes;
  final int lastMonthBytes;
  final int totalBytes;
  final List<DownloadSourceUsage> sources;
  final List<DownloadDayUsage> recentDays;

  /// Fractional change against last month, or null when last month was zero.
  double? get monthChange {
    if (lastMonthBytes <= 0) return null;
    return (monthBytes - lastMonthBytes) / lastMonthBytes;
  }
}

DownloadUsageSummary summarizeDownloadUsage(
  Map<String, Map<String, int>> usage, {
  required DateTime now,
  int recentDayCount = 7,
}) {
  final today = downloadDayKey(now);
  final month = downloadMonthKey(now);
  final previousMonth = downloadMonthKey(DateTime(now.year, now.month - 1, 1));
  var todayBytes = 0;
  var monthBytes = 0;
  var lastMonthBytes = 0;
  var totalBytes = 0;
  final bySource = <String, ({int today, int month})>{};
  usage.forEach((day, sources) {
    final inToday = day == today;
    final inMonth = day.startsWith(month);
    final inLastMonth = day.startsWith(previousMonth);
    sources.forEach((source, bytes) {
      totalBytes += bytes;
      if (inToday) todayBytes += bytes;
      if (inMonth) monthBytes += bytes;
      if (inLastMonth) lastMonthBytes += bytes;
      final current = bySource[source] ?? (today: 0, month: 0);
      bySource[source] = (
        today: current.today + (inToday ? bytes : 0),
        month: current.month + (inMonth ? bytes : 0),
      );
    });
  });
  final sourceRows = [
    for (final entry in bySource.entries)
      DownloadSourceUsage(
        sourceId: entry.key,
        todayBytes: entry.value.today,
        monthBytes: entry.value.month,
      ),
  ]..sort((a, b) {
      final monthOrder = b.monthBytes.compareTo(a.monthBytes);
      if (monthOrder != 0) return monthOrder;
      return a.sourceId.compareTo(b.sourceId);
    });
  final recent = <DownloadDayUsage>[];
  for (var offset = 0; offset < recentDayCount; offset++) {
    final day = downloadDayKey(
      DateTime(now.year, now.month, now.day).subtract(Duration(days: offset)),
    );
    final sources = usage[day];
    final bytes = sources == null
        ? 0
        : sources.values.fold<int>(0, (sum, value) => sum + value);
    recent.add(DownloadDayUsage(day: day, bytes: bytes));
  }
  return DownloadUsageSummary(
    todayBytes: todayBytes,
    monthBytes: monthBytes,
    lastMonthBytes: lastMonthBytes,
    totalBytes: totalBytes,
    sources: List.unmodifiable(sourceRows),
    recentDays: List.unmodifiable(recent),
  );
}

class DownloadUsageController extends Notifier<Map<String, Map<String, int>>> {
  @override
  Map<String, Map<String, int>> build() {
    final raw = ref.watch(preferencesProvider)?.getString(downloadUsagePrefsKey);
    return parseDownloadUsage(raw);
  }

  void record(String sourceId, int bytes, {DateTime? at}) {
    if (bytes <= 0 || sourceId.isEmpty) return;
    final when = at ?? DateTime.now();
    final day = downloadDayKey(when);
    final next = <String, Map<String, int>>{
      for (final entry in state.entries)
        entry.key: Map<String, int>.from(entry.value),
    };
    final forDay = next.putIfAbsent(day, () => <String, int>{});
    forDay[sourceId] = (forDay[sourceId] ?? 0) + bytes;
    final pruned = pruneDownloadUsage(next, DateTime.now());
    state = pruned;
    final preferences = ref.read(preferencesProvider);
    if (preferences != null) {
      unawaited(
        preferences.setString(downloadUsagePrefsKey, encodeDownloadUsage(pruned)),
      );
    }
  }

  void reset() {
    state = const <String, Map<String, int>>{};
    final preferences = ref.read(preferencesProvider);
    if (preferences != null) {
      unawaited(preferences.remove(downloadUsagePrefsKey));
    }
  }
}

final downloadUsageProvider =
    NotifierProvider<DownloadUsageController, Map<String, Map<String, int>>>(
      DownloadUsageController.new,
    );
