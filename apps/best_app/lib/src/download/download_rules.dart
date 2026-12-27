import 'package:shared_preferences/shared_preferences.dart';

/// Persisted rule keys owned by the Downloads tools. They stay beside the two
/// condition keys in `download_conditions.dart` and are plain preferences so a
/// rule survives a restart without a schema change in the app settings.
const String downloadScheduleEnabledKey = 'downloads_schedule_enabled';
const String downloadScheduleMinuteKey = 'downloads_schedule_minutes';
const String downloadScheduleWifiOnlyKey = 'downloads_schedule_wifi_only';
const String downloadAutoDeleteReadKey = 'downloads_auto_delete_read';
const String downloadAutoDeleteDaysKey = 'downloads_auto_delete_days';
const String downloadAutoDeleteCapKey = 'downloads_auto_delete_cap';
const String downloadRetryEnabledKey = 'downloads_retry_enabled';
const String downloadAutoSeriesEnabledKey = 'downloads_auto_series_enabled';
const String downloadAutoSeriesCapKey = 'downloads_auto_series_cap';
const String downloadQualityKey = 'downloads_quality';
const String downloadResumeReconnectKey = 'downloads_resume_reconnect';

/// Maximum chapters queued per refresh for one shelf work (M44).
const int downloadAutoSeriesMaxCap = 5;

/// Maximum chapters kept per work by the auto-delete cap rule (M42).
const int downloadAutoDeleteMaxCap = 20;

/// How many automatic retries a failed chapter gets before it waits for a
/// manual tap (M43). Delays grow 5s, 10s, 20s.
const int downloadMaxRetryAttempts = 3;

/// The scheduled start stays open for this long, so a 02:00 schedule can finish
/// a queue without cancelling it at 02:01.
const Duration downloadScheduleWindow = Duration(hours: 6);

/// Download quality preference. Sources without alternate resolutions always
/// deliver their original pages; the setting is stored so a quality-capable
/// source can honour it without another migration.
enum DownloadQuality { original, saver }

class DownloadRules {
  const DownloadRules({
    this.scheduleEnabled = false,
    this.scheduleMinute = 2 * 60,
    this.scheduleWifiOnly = true,
    this.autoDeleteRead = false,
    this.autoDeleteDays = 0,
    this.autoDeleteCap = 0,
    this.retryEnabled = true,
    this.autoSeriesEnabled = false,
    this.autoSeriesCap = 2,
    this.quality = DownloadQuality.original,
    this.resumeOnReconnect = true,
  });

  final bool scheduleEnabled;

  /// Minute of day (0–1439) when the scheduled window opens.
  final int scheduleMinute;
  final bool scheduleWifiOnly;
  final bool autoDeleteRead;
  final int autoDeleteDays;
  final int autoDeleteCap;
  final bool retryEnabled;
  final bool autoSeriesEnabled;
  final int autoSeriesCap;
  final DownloadQuality quality;
  final bool resumeOnReconnect;

  bool get hasAutoDelete => autoDeleteRead || autoDeleteDays > 0 || autoDeleteCap > 0;

  bool get hasSchedule => scheduleEnabled;

  static DownloadRules read(SharedPreferences? preferences) {
    if (preferences == null) return const DownloadRules();
    final minute = (preferences.getInt(downloadScheduleMinuteKey) ?? 120).clamp(0, 1439);
    final days = preferences.getInt(downloadAutoDeleteDaysKey) ?? 0;
    final cap = preferences.getInt(downloadAutoDeleteCapKey) ?? 0;
    final seriesCap = preferences.getInt(downloadAutoSeriesCapKey) ?? 2;
    final quality = preferences.getString(downloadQualityKey) == 'saver'
        ? DownloadQuality.saver
        : DownloadQuality.original;
    return DownloadRules(
      scheduleEnabled: preferences.getBool(downloadScheduleEnabledKey) ?? false,
      scheduleMinute: minute,
      scheduleWifiOnly: preferences.getBool(downloadScheduleWifiOnlyKey) ?? true,
      autoDeleteRead: preferences.getBool(downloadAutoDeleteReadKey) ?? false,
      autoDeleteDays: days < 0 ? 0 : days,
      autoDeleteCap: cap < 0 ? 0 : cap,
      retryEnabled: preferences.getBool(downloadRetryEnabledKey) ?? true,
      autoSeriesEnabled: preferences.getBool(downloadAutoSeriesEnabledKey) ?? false,
      autoSeriesCap: seriesCap.clamp(1, downloadAutoSeriesMaxCap),
      quality: quality,
      resumeOnReconnect: preferences.getBool(downloadResumeReconnectKey) ?? true,
    );
  }

  DownloadRules copyWith({
    bool? scheduleEnabled,
    int? scheduleMinute,
    bool? scheduleWifiOnly,
    bool? autoDeleteRead,
    int? autoDeleteDays,
    int? autoDeleteCap,
    bool? retryEnabled,
    bool? autoSeriesEnabled,
    int? autoSeriesCap,
    DownloadQuality? quality,
    bool? resumeOnReconnect,
  }) =>
      DownloadRules(
        scheduleEnabled: scheduleEnabled ?? this.scheduleEnabled,
        scheduleMinute: scheduleMinute ?? this.scheduleMinute,
        scheduleWifiOnly: scheduleWifiOnly ?? this.scheduleWifiOnly,
        autoDeleteRead: autoDeleteRead ?? this.autoDeleteRead,
        autoDeleteDays: autoDeleteDays ?? this.autoDeleteDays,
        autoDeleteCap: autoDeleteCap ?? this.autoDeleteCap,
        retryEnabled: retryEnabled ?? this.retryEnabled,
        autoSeriesEnabled: autoSeriesEnabled ?? this.autoSeriesEnabled,
        autoSeriesCap: autoSeriesCap ?? this.autoSeriesCap,
        quality: quality ?? this.quality,
        resumeOnReconnect: resumeOnReconnect ?? this.resumeOnReconnect,
      );
}

/// The next moment the scheduled window opens, always after [now].
DateTime downloadNextScheduleStart(DateTime now, int minuteOfDay) {
  final minute = minuteOfDay.clamp(0, 1439);
  final today = DateTime(now.year, now.month, now.day, minute ~/ 60, minute % 60);
  return now.isBefore(today) ? today : today.add(const Duration(days: 1));
}

/// The moment the open scheduled window closes. Callers check
/// [downloadScheduleIsActive] first; before the window it reflects the
/// previous day's window end.
DateTime downloadScheduleWindowEnd(DateTime now, int minuteOfDay) {
  final minute = minuteOfDay.clamp(0, 1439);
  var start = DateTime(now.year, now.month, now.day, minute ~/ 60, minute % 60);
  if (now.isBefore(start)) start = start.subtract(const Duration(days: 1));
  return start.add(downloadScheduleWindow);
}

/// True while a scheduled window opened at [minuteOfDay] is still running.
bool downloadScheduleIsActive(DateTime now, int minuteOfDay) {
  final minute = minuteOfDay.clamp(0, 1439);
  final start = DateTime(now.year, now.month, now.day, minute ~/ 60, minute % 60);
  if (now.isBefore(start)) return false;
  return now.isBefore(start.add(downloadScheduleWindow));
}

/// Wait grows with each automatic attempt: 5s, 10s, 20s.
Duration downloadRetryDelay(int attempt) {
  final step = attempt < 0 ? 0 : (attempt > 4 ? 4 : attempt);
  return Duration(seconds: 5 * (1 << step));
}

/// Network-shaped errors are worth resuming as soon as connectivity returns.
/// Storage and missing-source failures are not retried by the reconnect hook.
bool downloadErrorLooksLikeConnectivity(String? error) {
  if (error == null || error.isEmpty) return true;
  final text = error.toLowerCase();
  return text.contains('socket') ||
      text.contains('connection') ||
      text.contains('host lookup') ||
      text.contains('network') ||
      text.contains('timeout') ||
      text.contains('timed out') ||
      text.contains('unreachable') ||
      text.contains('clientexception') ||
      text.contains('offline') ||
      RegExp(r'http 5\d\d').hasMatch(text);
}

/// Reduces a work or chapter title to one safe archive path segment.
String downloadSafeName(String value, {String fallback = 'chapters'}) {
  final cleaned = value
      .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '_')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
  if (cleaned.isEmpty) return fallback;
  if (cleaned.length <= 80) return cleaned;
  return cleaned.substring(0, 80).trim();
}
