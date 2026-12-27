import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';

/// What a session was spent on.
enum SessionKind { reading, watching }

/// One started-and-finished timed session. Times are epoch milliseconds so the
/// log survives restarts and reads back without timezone gaps.
class ReadingSession {
  const ReadingSession({
    required this.id,
    required this.startedAt,
    required this.endedAt,
    required this.kind,
  });

  final int id;
  final int startedAt;
  final int endedAt;
  final SessionKind kind;

  Duration get duration {
    final millis = endedAt - startedAt;
    return millis <= 0 ? Duration.zero : Duration(milliseconds: millis);
  }

  /// Rounded down to whole minutes; the list also shows the exact clock range.
  int get minutes => duration.inMinutes;

  Map<String, Object> toJson() => {
    'id': id,
    'start': startedAt,
    'end': endedAt,
    'kind': kind.name,
  };

  static ReadingSession? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final start = (raw['start'] as num?)?.toInt() ?? 0;
    final end = (raw['end'] as num?)?.toInt() ?? 0;
    if (start <= 0 || end <= 0) return null;
    final id = (raw['id'] as num?)?.toInt() ?? end;
    return ReadingSession(
      id: id,
      startedAt: start,
      endedAt: end,
      kind: raw['kind'] == 'watching'
          ? SessionKind.watching
          : SessionKind.reading,
    );
  }
}

/// Stored sessions plus any session currently running.
class SessionLogState {
  const SessionLogState({
    this.sessions = const <ReadingSession>[],
    this.activeStartedAt,
    this.activeKind = SessionKind.reading,
  });

  final List<ReadingSession> sessions;
  final int? activeStartedAt;
  final SessionKind activeKind;

  bool get active => activeStartedAt != null;

  Map<String, Object?> toJson() => {
    'sessions': [for (final session in sessions) session.toJson()],
    'activeStart': activeStartedAt,
    'activeKind': activeKind.name,
  };
}

class SessionLogController extends Notifier<SessionLogState> {
  static const String _key = 'reading_sessions_v1';
  static const int _maxSessions = 200;

  @override
  SessionLogState build() {
    final raw = ref.watch(preferencesProvider)?.getString(_key);
    if (raw == null || raw.isEmpty) return const SessionLogState();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const SessionLogState();
      final sessions = <ReadingSession>[];
      final rawSessions = decoded['sessions'];
      if (rawSessions is List) {
        for (final item in rawSessions) {
          final session = ReadingSession.fromJson(item);
          if (session != null) sessions.add(session);
        }
      }
      final rawActive = decoded['activeStart'];
      final active = rawActive is num && rawActive.toInt() > 0
          ? rawActive.toInt()
          : null;
      final activeKind = decoded['activeKind'] == 'watching'
          ? SessionKind.watching
          : SessionKind.reading;
      return SessionLogState(
        sessions: List<ReadingSession>.unmodifiable(sessions),
        activeStartedAt: active,
        activeKind: activeKind,
      );
    } catch (_) {
      // A corrupt log is not worth blocking the screen for.
      return const SessionLogState();
    }
  }

  Future<void> start(SessionKind kind, DateTime now) async {
    if (state.active) return;
    state = SessionLogState(
      sessions: state.sessions,
      activeStartedAt: now.millisecondsSinceEpoch,
      activeKind: kind,
    );
    await _persist();
  }

  Future<void> stop(DateTime now) async {
    final started = state.activeStartedAt;
    if (started == null) return;
    final endedAt = now.millisecondsSinceEpoch;
    final session = ReadingSession(
      id: endedAt,
      startedAt: started,
      endedAt: endedAt >= started ? endedAt : started,
      kind: state.activeKind,
    );
    final sessions = <ReadingSession>[...state.sessions, session];
    if (sessions.length > _maxSessions) {
      sessions.removeRange(0, sessions.length - _maxSessions);
    }
    state = SessionLogState(
      sessions: List<ReadingSession>.unmodifiable(sessions),
    );
    await _persist();
  }

  Future<void> cancel() async {
    if (!state.active) return;
    state = SessionLogState(sessions: state.sessions);
    await _persist();
  }

  Future<void> remove(int id) async {
    final next = [
      for (final session in state.sessions)
        if (session.id != id) session,
    ];
    if (next.length == state.sessions.length) return;
    state = SessionLogState(
      sessions: List<ReadingSession>.unmodifiable(next),
      activeStartedAt: state.activeStartedAt,
      activeKind: state.activeKind,
    );
    await _persist();
  }

  Future<void> _persist() async {
    final preferences = ref.read(preferencesProvider);
    if (preferences == null) return;
    await preferences.setString(_key, jsonEncode(state.toJson()));
  }
}

final NotifierProvider<SessionLogController, SessionLogState>
readingSessionsProvider =
    NotifierProvider<SessionLogController, SessionLogState>(
      SessionLogController.new,
    );

/// Local Monday midnight for the week containing [now].
DateTime startOfWeek(DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  return today.subtract(Duration(days: today.weekday - 1));
}

/// Sessions started inside the week containing [now], newest first.
List<ReadingSession> sessionsThisWeek(
  List<ReadingSession> sessions,
  DateTime now,
) {
  final start = startOfWeek(now).millisecondsSinceEpoch;
  final end = startOfWeek(now)
      .add(const Duration(days: 7))
      .millisecondsSinceEpoch;
  return [
    for (final session in sessions)
      if (session.startedAt >= start && session.startedAt < end) session,
  ];
}

/// Total seconds across the given sessions, never negative.
int totalSessionSeconds(Iterable<ReadingSession> sessions) {
  var seconds = 0;
  for (final session in sessions) {
    seconds += session.duration.inSeconds;
  }
  return seconds;
}

/// Formats seconds as `1h 05m` or `12m` without locale digits; callers pair it
/// with a localized unit where needed.
String formatSessionDuration(int seconds) {
  final safe = seconds < 0 ? 0 : seconds;
  final hours = safe ~/ 3600;
  final minutes = (safe % 3600) ~/ 60;
  if (hours > 0) {
    return '${hours}h ${minutes.toString().padLeft(2, '0')}m';
  }
  if (minutes > 0) return '${minutes}m';
  return '${safe}s';
}
