import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:best_domain/best_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'reading_sessions.dart';
import 'stats_analytics.dart';
import 'stats_goals.dart';

/// Builds the JSON document for M94. Everything in it is local data the screen
/// already showed; nothing is fetched for an export.
String encodeStatsJson({
  required ReadingStats stats,
  required LibraryBreakdown breakdown,
  ReadingGoal? goal,
  GoalProgress? goalProgress,
  PeriodComparison? comparison,
  VideoStatsSnapshot? video,
  List<ReadingSession> sessions = const <ReadingSession>[],
}) {
  final document = <String, Object?>{
    'exportedAt': DateTime.now().toIso8601String(),
    'totals': {
      'works': stats.works,
      'units': stats.units,
      'completedUnits': stats.completedUnits,
      'pages': stats.pages,
      'minutes': stats.minutes,
      'streakDays': stats.streakDays,
    },
    'week': [
      for (final day in stats.week)
        {
          'day': day.day,
          'pages': day.pages,
          'minutes': day.minutes,
          'units': day.units,
        },
    ],
    'goal': goal == null
        ? null
        : {
            'period': goal.period.name,
            'metric': goal.metric.name,
            'target': goal.target,
            if (goalProgress != null) 'current': goalProgress.current,
            if (goalProgress != null) 'achieved': goalProgress.achieved,
          },
    if (comparison != null)
      'periodComparison': {
        'currentMonth': {
          'pages': comparison.current.pages,
          'minutes': comparison.current.minutes,
          'units': comparison.current.units,
          'downloads': comparison.current.downloads,
        },
        'previousMonth': {
          'pages': comparison.previous.pages,
          'minutes': comparison.previous.minutes,
          'units': comparison.previous.units,
          'downloads': comparison.previous.downloads,
        },
      },
    'breakdown': {
      'sources': [
        for (final item in breakdown.sources)
          {
            'sourceId': item.sourceId,
            'works': item.works,
            'units': item.units,
            'completedUnits': item.completedUnits,
          },
      ],
      'kinds': [
        for (final item in breakdown.kinds)
          {
            'kind': item.kind.name,
            'works': item.works,
            'units': item.units,
            'completedUnits': item.completedUnits,
          },
      ],
      'categories': [
        for (final item in breakdown.categories)
          {
            'category': item.tag,
            'works': item.works,
            'units': item.units,
            'completedUnits': item.completedUnits,
          },
      ],
    },
    if (video != null)
      'video': {
        'watchedSeconds': video.watchedSeconds,
        'startedEpisodes': video.startedEpisodes,
        'completedEpisodes': video.completedEpisodes,
        'averageProgress': video.averageProgress,
        'averagePlaybackSpeed': video.averageSpeed,
        'skipRatio': video.skipRatio,
      },
    'sessions': [
      for (final session in sessions)
        {
          'id': session.id,
          'startedAt': session.startedAt,
          'endedAt': session.endedAt,
          'seconds': session.duration.inSeconds,
          'kind': session.kind.name,
        },
    ],
  };
  return const JsonEncoder.withIndent('  ').convert(document);
}

String _csvCell(Object? value) {
  final text = value == null ? '' : '$value';
  if (text.contains(',') || text.contains('"') || text.contains('\n')) {
    return '"${text.replaceAll('"', '""')}"';
  }
  return text;
}

String _csv(List<List<Object?>> rows) =>
    rows.map((row) => row.map(_csvCell).join(',')).join('\n');

/// One flat CSV with a `section,label,a,b,c` shape so it opens cleanly in a
/// spreadsheet and keeps every breakdown group readable.
String encodeStatsCsv({
  required ReadingStats stats,
  required LibraryBreakdown breakdown,
  ReadingGoal? goal,
  GoalProgress? goalProgress,
  PeriodComparison? comparison,
  VideoStatsSnapshot? video,
  List<ReadingSession> sessions = const <ReadingSession>[],
}) {
  final rows = <List<Object?>>[
    ['section', 'label', 'a', 'b', 'c'],
    ['totals', 'works', stats.works, '', ''],
    ['totals', 'units', stats.units, '', ''],
    ['totals', 'completed_units', stats.completedUnits, '', ''],
    ['totals', 'pages', stats.pages, '', ''],
    ['totals', 'minutes', stats.minutes, '', ''],
    ['totals', 'streak_days', stats.streakDays, '', ''],
    for (final day in stats.week)
      ['week', day.day, day.pages, day.minutes, day.units],
    if (goal != null)
      [
        'goal',
        '${goal.period.name}_${goal.metric.name}',
        goal.target,
        goalProgress?.current ?? '',
        goalProgress?.achieved ?? '',
      ],
    if (comparison != null) ...[
      [
        'comparison',
        'pages',
        comparison.current.pages,
        comparison.previous.pages,
        comparison.pageDelta,
      ],
      [
        'comparison',
        'minutes',
        comparison.current.minutes,
        comparison.previous.minutes,
        comparison.minuteDelta,
      ],
      [
        'comparison',
        'units',
        comparison.current.units,
        comparison.previous.units,
        comparison.unitDelta,
      ],
      [
        'comparison',
        'downloads',
        comparison.current.downloads,
        comparison.previous.downloads,
        comparison.downloadDelta,
      ],
    ],
    for (final item in breakdown.sources)
      ['source', item.sourceId, item.works, item.units, item.completedUnits],
    for (final item in breakdown.kinds)
      ['kind', item.kind.name, item.works, item.units, item.completedUnits],
    for (final item in breakdown.categories)
      [
        'category',
        item.tag.isEmpty ? 'uncategorized' : item.tag,
        item.works,
        item.units,
        item.completedUnits,
      ],
    if (video != null)
      [
        'video',
        'episodes',
        video.watchedMinutes,
        video.completedEpisodes,
        video.averageSpeed,
      ],
    for (final session in sessions)
      [
        'session',
        session.kind.name,
        session.startedAt,
        session.endedAt,
        session.duration.inSeconds,
      ],
  ];
  return _csv(rows);
}

/// Writes [content] to a temporary file and hands it to the system share
/// sheet. Never uploads from here.
Future<void> shareStatsFile({
  required String fileName,
  required String content,
  required String mimeType,
  required String title,
  Rect? origin,
}) async {
  final directory = await getTemporaryDirectory();
  final file = File('${directory.path}/$fileName');
  await file.writeAsString(content);
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(file.path, mimeType: mimeType)],
      title: title,
      subject: title,
      sharePositionOrigin: origin,
    ),
  );
}

/// Captures the summary card behind [boundaryKey] as a PNG. Returns null when
/// the widget is not mounted or has not painted yet.
Future<Uint8List?> captureBoundaryPng(
  GlobalKey boundaryKey, {
  double pixelRatio = 2.0,
}) async {
  final boundary =
      boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
  if (boundary == null) return null;
  if (boundary.debugNeedsPaint) {
    await Future<void>.delayed(const Duration(milliseconds: 32));
  }
  final image = await boundary.toImage(
    pixelRatio: pixelRatio.clamp(1.0, 3.0).toDouble(),
  );
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}

Future<void> shareStatsPng({
  required Uint8List bytes,
  required String fileName,
  required String title,
  Rect? origin,
}) async {
  final directory = await getTemporaryDirectory();
  final file = File('${directory.path}/$fileName');
  await file.writeAsBytes(bytes, flush: true);
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(file.path, mimeType: 'image/png')],
      title: title,
      subject: title,
      sharePositionOrigin: origin,
    ),
  );
}
