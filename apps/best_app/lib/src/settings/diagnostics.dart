import 'dart:convert';

/// One line in the in-memory diagnostics ring buffer.
class DiagnosticsEntry {
  const DiagnosticsEntry({
    required this.at,
    required this.level,
    required this.message,
  });

  final DateTime at;
  final String level;
  final String message;

  Map<String, Object?> toJson() => <String, Object?>{
        'at': at.toUtc().toIso8601String(),
        'level': level,
        'message': message,
      };
}

/// A tiny ring buffer for app events worth attaching to a diagnostics export.
///
/// Nothing here is persisted: a restart starts a fresh buffer, which keeps the
/// log free of reading history or persistent tracking.
class DiagnosticsLog {
  DiagnosticsLog._();

  static final DiagnosticsLog instance = DiagnosticsLog._();
  static const int _limit = 200;

  final List<DiagnosticsEntry> _entries = <DiagnosticsEntry>[];

  List<DiagnosticsEntry> get entries => List.unmodifiable(_entries);

  void add(String message, {String level = 'info'}) {
    _entries.add(DiagnosticsEntry(
      at: DateTime.now(),
      level: level,
      message: message,
    ));
    if (_entries.length > _limit) {
      _entries.removeRange(0, _entries.length - _limit);
    }
  }

  void clear() => _entries.clear();
}

/// Serializes the reviewed bundle as pretty JSON.
String encodeDiagnosticsBundle({
  required String appVersion,
  required String appBuild,
  required String platform,
  required String operatingSystem,
  required String dartVersion,
  required Map<String, Object?> settingsSummary,
  required List<Map<String, Object?>> sources,
  required List<DiagnosticsEntry> logs,
  DateTime? generatedAt,
}) {
  final bundle = <String, Object?>{
    'format': 'best.diagnostics',
    'version': 1,
    'generatedAt': (generatedAt ?? DateTime.now()).toUtc().toIso8601String(),
    'versions': <String, Object?>{
      'app': appVersion,
      'build': appBuild,
      'platform': platform,
      'os': operatingSystem,
      'dart': dartVersion,
    },
    'settings': settingsSummary,
    'sources': sources,
    'logs': [for (final entry in logs) entry.toJson()],
  };
  return const JsonEncoder.withIndent('  ').convert(bundle);
}
