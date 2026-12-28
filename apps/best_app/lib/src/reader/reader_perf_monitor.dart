import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';
import 'reader_perf_lab.dart';

/// Rolling frame-timing statistics computed from real Flutter frame timings.
///
/// The overlay listens to [WidgetsBinding.addTimingsCallback] and feeds the
/// combined build + raster duration of each frame into [fromDurations]. All
/// values are defensive: negative, NaN and infinite samples are ignored.
class ReaderFrameStats {
  const ReaderFrameStats({
    required this.sampleCount,
    required this.averageMs,
    required this.p95Ms,
    required this.fps,
    required this.slowFrameCount,
    required this.verdict,
  });

  static const String verdictIdle = 'idle';
  static const String verdictOk = 'ok';
  static const String verdictWarn = 'warn';
  static const String verdictSlow = 'slow';

  static const ReaderFrameStats empty = ReaderFrameStats(
    sampleCount: 0,
    averageMs: 0,
    p95Ms: 0,
    fps: 0,
    slowFrameCount: 0,
    verdict: verdictIdle,
  );

  final int sampleCount;
  final double averageMs;
  final double p95Ms;
  final double fps;
  final int slowFrameCount;
  final String verdict;

  /// Builds stats from raw per-frame durations in milliseconds.
  ///
  /// The verdict is based on the p95 frame: at or below [budgetMs] is `ok`,
  /// at or below [slowThresholdMs] is `warn`, otherwise `slow`.
  factory ReaderFrameStats.fromDurations(
    List<double> frameMs, {
    int budgetMs = 16,
    int slowThresholdMs = 33,
  }) {
    final List<double> valid = <double>[];
    for (final double sample in frameMs) {
      if (!sample.isFinite || sample < 0) continue;
      valid.add(sample);
    }
    if (valid.isEmpty) return empty;
    valid.sort();
    var total = 0.0;
    var slow = 0;
    for (final double sample in valid) {
      total += sample;
      if (sample > slowThresholdMs) slow++;
    }
    final double average = total / valid.length;
    final int rawIndex = ((valid.length - 1) * 0.95).ceil();
    final int p95Index = rawIndex < 0
        ? 0
        : rawIndex >= valid.length
        ? valid.length - 1
        : rawIndex;
    final double p95 = valid[p95Index];
    final double fps = average > 0 ? 1000 / average : 0;
    final String verdict = p95 <= budgetMs
        ? verdictOk
        : p95 <= slowThresholdMs
        ? verdictWarn
        : verdictSlow;
    return ReaderFrameStats(
      sampleCount: valid.length,
      averageMs: average,
      p95Ms: p95,
      fps: fps,
      slowFrameCount: slow,
      verdict: verdict,
    );
  }

  String get summary {
    if (sampleCount == 0) return '-- fps · -- ms';
    return '${fps.toStringAsFixed(0)} fps · ${averageMs.toStringAsFixed(1)} ms';
  }
}

/// Compact, non-interactive frame-rate chip for the reader stack.
///
/// Reads [ReaderPerfLabStore.showFrameOverlay] (off by default) and renders a
/// `Positioned` chip only while enabled; otherwise it collapses to an empty
/// box so the reader layout is untouched. No timers are scheduled; timings
/// arrive from the Flutter engine and rebuilds are throttled to 500 ms.
class ReaderPerfOverlay extends ConsumerStatefulWidget {
  const ReaderPerfOverlay({super.key});

  @override
  ConsumerState<ReaderPerfOverlay> createState() => _ReaderPerfOverlayState();
}

class _ReaderPerfOverlayState extends ConsumerState<ReaderPerfOverlay> {
  static const int _maxSamples = 120;
  static const int _minRebuildGapMs = 500;

  final List<double> _samples = <double>[];
  final Stopwatch _rebuildClock = Stopwatch();
  ReaderFrameStats _stats = ReaderFrameStats.empty;

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  @override
  void dispose() {
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    super.dispose();
  }

  void _onTimings(List<FrameTiming> timings) {
    if (!mounted || timings.isEmpty) return;
    var added = false;
    for (final FrameTiming timing in timings) {
      final int micros =
          timing.buildDuration.inMicroseconds +
          timing.rasterDuration.inMicroseconds;
      if (micros < 0) continue;
      _samples.add(micros / 1000.0);
      added = true;
    }
    if (!added) return;
    if (_samples.length > _maxSamples) {
      _samples.removeRange(0, _samples.length - _maxSamples);
    }
    if (_stats.sampleCount > 0 &&
        _rebuildClock.elapsedMilliseconds < _minRebuildGapMs) {
      return;
    }
    if (!mounted) return;
    final prefs = ref.read(preferencesProvider);
    final ReaderFrameStats next = ReaderFrameStats.fromDurations(
      _samples,
      budgetMs: ReaderPerfLabStore.frameBudgetMs(prefs),
      slowThresholdMs: ReaderPerfLabStore.slowThresholdMs(prefs),
    );
    _rebuildClock
      ..reset()
      ..start();
    if (!mounted) return;
    setState(() => _stats = next);
  }

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(preferencesProvider);
    if (!ReaderPerfLabStore.showFrameOverlay(prefs)) {
      return const SizedBox.shrink();
    }
    final ReaderFrameStats stats = _stats;
    final Color accent = switch (stats.verdict) {
      ReaderFrameStats.verdictSlow => const Color(0xFFFF8A80),
      ReaderFrameStats.verdictWarn => const Color(0xFFFFD180),
      _ => const Color(0xFFA5D6A7),
    };
    return Positioned(
      top: MediaQuery.paddingOf(context).top + 8,
      right: 12,
      child: IgnorePointer(
        child: Material(
          key: const ValueKey('reader-perf-overlay'),
          color: const Color(0xE60E1420),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(color: accent.withValues(alpha: 0.65)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Text(
              stats.summary,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                color: accent,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
