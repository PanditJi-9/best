import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../l10n/generated/app_localizations.dart';
import '../labels.dart';
import '../navigation.dart';
import '../providers.dart';
import '../watch/watch_models.dart';
import '../watch/watch_panels.dart';
import '../widgets/chapter_list_sheet.dart';

/// How the video surface fills the player area.
enum _VideoFit { contain, cover, stretch }

/// The video surface for an episode.
///
/// The screen owns one [VideoPlayerController] and one progress row. Every
/// five seconds (and on pause, back and dispose) the position is written in
/// seconds, so the shelf can offer the same episode on the next launch. The
/// player is intentionally dark in both themes: video is the content, not the
/// chrome around it.
class WatchScreen extends ConsumerWidget {
  const WatchScreen({
    super.key,
    required this.sourceId,
    required this.url,
    required this.unitUrl,
    this.fromStart = false,
  });

  final String sourceId;
  final String url;
  final String unitUrl;
  final bool fromStart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final key = (sourceId: sourceId, url: url, unitUrl: unitUrl);
    final data = ref.watch(watchProvider(key));

    final userTheme = Theme.of(context);
    final playerTheme = userTheme.brightness == Brightness.dark
        ? userTheme
        : bestThemeForPreset(ref.watch(themePresetProvider), Brightness.dark);

    return Theme(
      data: playerTheme,
      child: data.when(
        loading: () => _PlayerScaffold(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(color: Colors.white70),
                const SizedBox(height: 18),
                Text(
                  l10n.playbackPreparing,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
        error: (error, stack) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
          ),
          body: EmptyState(
            icon: Icons.play_disabled_outlined,
            title: error is SourceNotInstalled
                ? l10n.sourceNotInstalledTitle
                : l10n.playbackError,
            body: error is SourceNotInstalled
                ? l10n.sourceNotInstalledBody
                : error is TimeoutException
                ? l10n.playbackTimeoutBody
                : l10n.playbackErrorHint,
            action: FilledButton.icon(
              onPressed: error is SourceNotInstalled
                  ? () => context.push(Routes.sources)
                  : () => ref.invalidate(watchProvider(key)),
              icon: Icon(
                error is SourceNotInstalled
                    ? Icons.extension_outlined
                    : Icons.refresh,
                size: 18,
              ),
              label: Text(
                error is SourceNotInstalled ? l10n.directoryTitle : l10n.retry,
              ),
            ),
          ),
        ),
        data: (data) => _WatchView(
          key: ValueKey(data.unit.id),
          data: data,
          fromStart: fromStart,
        ),
      ),
    );
  }
}

class _PlayerScaffold extends StatelessWidget {
  const _PlayerScaffold({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(child: child),
          PositionedDirectional(
            top: MediaQuery.paddingOf(context).top + 4,
            start: 4,
            child: IconButton(
              tooltip: AppLocalizations.of(context).backToSeries,
              onPressed: () => _leave(context),
              icon: const BackButtonIcon(),
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}

class _WatchView extends ConsumerStatefulWidget {
  const _WatchView({super.key, required this.data, this.fromStart = false});

  final WatchData data;
  final bool fromStart;

  @override
  ConsumerState<_WatchView> createState() => _WatchViewState();
}

class _WatchViewState extends ConsumerState<_WatchView> {
  late final LibraryRepository _repository;
  VideoPlayerController? _controller;
  bool _ready = false;
  bool _timedOut = false;
  String? _error;
  bool _controlsVisible = true;
  bool _fullscreen = false;
  bool _awake = false;
  bool _saving = false;
  bool _episodeSheetOpen = false;
  bool _openingEpisode = false;
  bool _completedSaved = false;
  bool _locked = false;
  bool _optionsSheetOpen = false;
  bool _markersSheetOpen = false;
  bool _autoAdvance = false;
  bool _rotationLocked = false;
  bool _minimized = false;
  bool _looping = false;
  int _seekStep = 10;
  _VideoFit _fitMode = _VideoFit.contain;
  int? _sleepMinutes;
  Duration? _sleepRemaining;
  Timer? _sleepTimer;
  Timer? _autoAdvanceTimer;
  Timer? _statsTimer;
  int _autoAdvanceLeft = 0;
  int _lastSavedSecond = -1;

  // M51–M60: queue progress, timeline markers, bookmarks, A–B loop, skip
  // points, gesture prefs, quality pref and playback stats.
  Map<String, UnitProgress> _unitProgress = const {};
  List<WatchMarker> _markers = const [];
  List<WatchBookmark> _bookmarks = const [];
  WatchSkipPoints _skipPoints = const WatchSkipPoints();
  bool _skipAuto = false;
  int? _activeSkip;
  int? _loopA;
  int? _loopB;
  String _qualityPref = WatchQuality.auto;
  bool _statsOverlay = false;
  WatchGestureSettings _gestures = const WatchGestureSettings();
  double _brightness = 1;
  double _volumeVisual = 1.0;
  String? _verticalHudKind; // 'brightness' | 'volume'
  double? _preHoldSpeed;
  bool _holding2x = false;
  int _cumulativeSeekDelta = 0;
  double _swipeDx = 0;
  int _swipePreviewSeconds = 0;
  bool _swipePreviewing = false;
  Duration _bufferingTotal = Duration.zero;
  DateTime? _bufferingSince;

  /// Whole seconds of playback not yet written to the activity log. A save
  /// lands every five seconds, so this is a coarse clock, not a stopwatch.
  int _watchedSeconds = 0;

  /// Captions for this stream. Empty when the source ships none, or when the
  /// file could not be read: a broken subtitle must never stop a film.
  List<SubtitleCue> _cues = const [];
  bool _subtitlesOn = true;
  String? _subtitleText;

  static const List<double> _speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];
  static const String _speedPrefKey = 'watch_playback_speed';
  static const String _seekStepPrefKey = 'watch_seek_step';
  static const String _fitPrefKey = 'watch_video_fit';
  static const String _autoAdvancePrefKey = 'watch_auto_advance';
  static const String _rotationLockPrefKey = 'watch_rotation_lock';
  static const List<int> _seekSteps = [5, 10, 15, 30];
  static const List<int> _sleepChoices = [5, 10, 15, 30, 60];
  static const int _autoAdvanceSeconds = 5;

  int _attempt = 0;
  double _speed = 1;
  double? _dragSeconds;
  Timer? _hideTimer;
  Timer? _feedbackTimer;
  Offset? _doubleTapPosition;

  /// The last double-tap seek (or skip button) shown over the picture.
  ({IconData icon, String label, bool forward})? _seekFeedback;

  /// A completed unit is never moved backwards by a replay. The row keeps its
  /// end position until the person finishes the episode again.
  bool get _wasCompleted => widget.data.progress?.completed ?? false;

  @override
  void initState() {
    super.initState();
    _repository = ref.read(repositoryProvider);
    _completedSaved = _wasCompleted;
    final preferences = ref.read(preferencesProvider);
    final storedSpeed = preferences?.getDouble(_speedPrefKey);
    if (storedSpeed != null && _speeds.contains(storedSpeed)) {
      _speed = storedSpeed;
    }
    final storedStep = preferences?.getInt(_seekStepPrefKey);
    if (storedStep != null && _seekSteps.contains(storedStep)) {
      _seekStep = storedStep;
    }
    final storedFit = preferences?.getString(_fitPrefKey);
    _fitMode = _VideoFit.values.firstWhere(
      (mode) => mode.name == storedFit,
      orElse: () => _VideoFit.contain,
    );
    _autoAdvance = preferences?.getBool(_autoAdvancePrefKey) ?? false;
    _rotationLocked = preferences?.getBool(_rotationLockPrefKey) ?? false;
    final unitId = widget.data.unit.id;
    _markers = WatchStore.readMarkers(preferences, unitId);
    _bookmarks = WatchStore.readBookmarks(preferences, unitId);
    _skipPoints = WatchStore.readSkipPoints(preferences, unitId);
    _skipAuto = WatchStore.readSkipAuto(preferences, unitId);
    _qualityPref = WatchStore.readQuality(preferences);
    _statsOverlay = preferences?.getBool(WatchStore.statsKey) ?? false;
    _gestures = WatchStore.readGestures(preferences);
    if (_statsOverlay) _startStatsTimer();
    unawaited(_loadUnitProgress());
    unawaited(_open());
  }

  Future<void> _loadUnitProgress() async {
    try {
      final rows = await _repository.allProgress();
      if (!mounted) return;
      setState(() {
        _unitProgress = {for (final row in rows) row.unitId: row};
      });
    } catch (_) {
      // Queue progress is decoration; playback never waits on it.
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _feedbackTimer?.cancel();
    _sleepTimer?.cancel();
    _autoAdvanceTimer?.cancel();
    _statsTimer?.cancel();
    _saveFinal();
    final controller = _controller;
    controller?.removeListener(_onValue);
    unawaited(controller?.dispose() ?? Future<void>.value());
    unawaited(_keepAwake(false));
    if (_fullscreen) {
      unawaited(SystemChrome.setPreferredOrientations(const []));
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    }
    super.dispose();
  }

  Future<void> _open() async {
    final attempt = ++_attempt;
    final previous = _controller;
    _controller = null;
    if (previous != null) {
      previous.removeListener(_onValue);
      await previous.dispose();
    }
    if (!mounted) return;
    _feedbackTimer?.cancel();
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _autoAdvanceTimer?.cancel();
    _autoAdvanceTimer = null;
    setState(() {
      _ready = false;
      _timedOut = false;
      _error = null;
      _dragSeconds = null;
      _seekFeedback = null;
      _sleepMinutes = null;
      _sleepRemaining = null;
      _autoAdvanceLeft = 0;
      _activeSkip = null;
      _minimized = false;
      _looping = false;
      _swipePreviewSeconds = 0;
      _swipePreviewing = false;
      _bufferingTotal = Duration.zero;
      _bufferingSince = null;
    });

    final controller = VideoPlayerController.networkUrl(
      Uri.parse(widget.data.stream.url),
      httpHeaders: widget.data.stream.headers,
    );
    _controller = controller;
    controller.addListener(_onValue);
    unawaited(_loadSubtitles());

    try {
      // A codec that never reports ready must not leave the viewer on a black
      // screen forever. Thirty seconds is already generous for a slow source.
      await controller.initialize().timeout(const Duration(seconds: 30));
      if (!mounted || attempt != _attempt) {
        await controller.dispose();
        return;
      }

      final start = widget.fromStart
          ? Duration.zero
          : PlaybackProgress.resumeAt(
              savedSeconds: widget.data.progress?.position ?? 0,
              duration: controller.value.duration,
            );
      if (start > Duration.zero) {
        await controller.seekTo(start);
      }
      await controller.setPlaybackSpeed(_speed);
      await controller.play();
      await _keepAwake(true);
      if (!mounted || attempt != _attempt) return;

      setState(() => _ready = true);
      _scheduleHide();
    } on TimeoutException {
      if (!mounted || attempt != _attempt) return;
      // The timeout body is localized; no raw exception text is shown for it.
      setState(() {
        _timedOut = true;
        _error = '';
      });
    } catch (error) {
      if (!mounted || attempt != _attempt) return;
      setState(() => _error = '$error'.trim());
    }
  }

  /// Reads the caption track once per stream: a bundled `asset://` file, or a
  /// URL from the source. Failure is silent and the CC button stays hidden.
  Future<void> _loadSubtitles() async {
    final url = widget.data.stream.subtitleUrl;
    if (url == null) {
      if (mounted && _cues.isNotEmpty) {
        setState(() {
          _cues = const [];
          _subtitleText = null;
        });
      }
      return;
    }
    try {
      final String raw;
      if (url.startsWith('asset://')) {
        raw = await rootBundle.loadString(url.substring('asset://'.length));
      } else {
        final response = await ref.read(httpClientProvider).get(Uri.parse(url));
        if (response.statusCode != 200) return;
        raw = utf8.decode(response.bodyBytes, allowMalformed: true);
      }
      final cues = Subtitles.parse(raw);
      if (!mounted || cues.isEmpty) return;
      setState(() {
        _cues = cues;
        _subtitleText = null;
      });
    } catch (_) {
      // Captions are a bonus, not a requirement.
    }
  }

  /// Only rebuilds when the visible line changes, not on every player tick.
  void _syncSubtitle(Duration position) {
    final text = _subtitlesOn && _cues.isNotEmpty
        ? Subtitles.textAt(_cues, position)
        : null;
    if (text == _subtitleText) return;
    setState(() => _subtitleText = text);
  }

  void _toggleSubtitles() {
    setState(() {
      _subtitlesOn = !_subtitlesOn;
      if (!_subtitlesOn) _subtitleText = null;
    });
    _showControls();
  }

  void _onValue() {
    final controller = _controller;
    if (controller == null || !mounted) return;
    final value = controller.value;

    if (value.hasError && _error == null) {
      // An empty detail still shows the localized error state; the raw
      // platform text is optional technical detail, never the headline.
      setState(() => _error = value.errorDescription?.trim() ?? '');
      return;
    }
    if (!value.isInitialized) return;

    _syncSubtitle(value.position);
    _maybeSave(value);
    _trackBuffering(value);
    unawaited(_keepAwake(value.isPlaying));
    _maybeLoop(value);
    final skip = _skipPromptFor(value);
    if (skip != _activeSkip) setState(() => _activeSkip = skip);
    if (value.isCompleted) {
      // Bring back replay and next-episode actions when the episode ends.
      if (!value.isPlaying) _maybeStartAutoAdvance();
      if (!_controlsVisible) _showControls();
    } else {
      _cancelAutoAdvance();
    }
  }

  void _trackBuffering(VideoPlayerValue value) {
    if (value.isBuffering) {
      _bufferingSince ??= DateTime.now();
    } else if (_bufferingSince != null) {
      _bufferingTotal += DateTime.now().difference(_bufferingSince!);
      _bufferingSince = null;
    }
  }

  Duration get _liveBuffering {
    final since = _bufferingSince;
    if (since == null) return _bufferingTotal;
    return _bufferingTotal + DateTime.now().difference(since);
  }

  /// Effective skip points: manual values win; auto fills in a short opening
  /// and closing estimate for works with no hand-set points.
  WatchSkipPoints _effectiveSkip(Duration duration) {
    if (!_skipAuto) return _skipPoints;
    final total = duration.inSeconds;
    return WatchSkipPoints(
      introStart:
          _skipPoints.introStart ??
          ((_skipPoints.introEnd ?? 0) > 0 ? 0 : (total > 150 ? 0 : null)),
      introEnd: _skipPoints.introEnd ?? (total > 150 ? 20 : null),
      outroStart: _skipPoints.outroStart ?? (total > 150 ? total - 25 : null),
    );
  }

  int? _skipPromptFor(VideoPlayerValue value) {
    if (value.isCompleted) return null;
    final total = value.duration.inSeconds;
    if (total <= 0) return null;
    final pos = value.position.inSeconds;
    final points = _effectiveSkip(value.duration);
    final introStart = points.introStart;
    final introEnd = points.introEnd;
    if (introStart != null &&
        introEnd != null &&
        introEnd > introStart &&
        introEnd < total &&
        pos >= introStart &&
        pos < introEnd - 1) {
      return 0;
    }
    final outroStart = points.outroStart;
    if (outroStart != null &&
        outroStart > 0 &&
        outroStart < total &&
        pos >= outroStart &&
        pos < total - 1) {
      return 1;
    }
    return null;
  }

  Future<void> _skipActive() async {
    final controller = _controller;
    final skip = _activeSkip;
    if (controller == null || skip == null) return;
    final value = controller.value;
    if (skip == 0) {
      final points = _effectiveSkip(value.duration);
      final end = points.introEnd;
      if (end != null) {
        await controller.seekTo(Duration(seconds: end));
      }
    } else {
      await controller.seekTo(value.duration);
    }
    if (!mounted) return;
    setState(() => _activeSkip = null);
    _showControls();
  }

  void _maybeLoop(VideoPlayerValue value) {
    final a = _loopA;
    final b = _loopB;
    if (a == null || b == null || b <= a || _looping || value.isCompleted) {
      return;
    }
    if (value.position.inMilliseconds < b * 1000) return;
    final controller = _controller;
    if (controller == null) return;
    _looping = true;
    unawaited(
      controller.seekTo(Duration(seconds: a)).whenComplete(() {
        _looping = false;
      }),
    );
  }

  void _maybeSave(VideoPlayerValue value) {
    if (_saving) return;
    final finished = PlaybackProgress.isFinished(
      position: value.position,
      duration: value.duration,
    );
    if (_wasCompleted && !finished) return;

    final second = value.position.inSeconds;
    if (!finished && (second - _lastSavedSecond).abs() < 5) return;
    if (finished && _completedSaved) return;

    final row = PlaybackProgress.toProgress(
      unitId: widget.data.unit.id,
      position: value.position,
      duration: value.duration,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      completed: _wasCompleted,
    );
    if (row == null) return;

    _lastSavedSecond = second;
    if (finished) _completedSaved = true;
    if (value.isPlaying) {
      _watchedSeconds += 5;
      if (_watchedSeconds >= 60) {
        final minutes = _watchedSeconds ~/ 60;
        _watchedSeconds -= minutes * 60;
        unawaited(_repository.recordActivity(minutes: minutes));
      }
    }
    _saving = true;
    unawaited(
      _repository.saveProgress(row).whenComplete(() {
        _saving = false;
      }),
    );
  }

  void _saveFinal() {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final value = controller.value;
    final finished = PlaybackProgress.isFinished(
      position: value.position,
      duration: value.duration,
    );
    if (_wasCompleted && !finished) return;

    final row = PlaybackProgress.toProgress(
      unitId: widget.data.unit.id,
      position: value.position,
      duration: value.duration,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      completed: _wasCompleted,
    );
    if (row == null) return;
    unawaited(_repository.saveProgress(row));
  }

  Future<void> _keepAwake(bool enabled) async {
    if (_awake == enabled) return;
    _awake = enabled;
    try {
      await WakelockPlus.toggle(enable: enabled);
    } catch (_) {
      // A platform without the plugin still plays video; the screen dimming is
      // a comfort issue, not a reason to fail the episode.
    }
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (_locked ||
        _minimized ||
        _episodeSheetOpen ||
        _optionsSheetOpen ||
        _markersSheetOpen ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted || _locked) return;
      final value = _controller?.value;
      if (value != null && value.isPlaying && !value.isCompleted) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  void _showControls() {
    if (_locked || _minimized) return;
    if (!_controlsVisible) setState(() => _controlsVisible = true);
    _scheduleHide();
  }

  void _toggleControls() {
    if (_locked || _minimized) return;
    _hideTimer?.cancel();
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) _scheduleHide();
  }

  Future<void> _togglePlay() async {
    final controller = _controller;
    if (controller == null) return;
    final value = controller.value;

    if (value.isCompleted) {
      _autoAdvanceTimer?.cancel();
      _autoAdvanceTimer = null;
      if (_autoAdvanceLeft != 0) setState(() => _autoAdvanceLeft = 0);
      await controller.seekTo(Duration.zero);
      await controller.play();
      _showControls();
      return;
    }
    if (value.isPlaying) {
      await controller.pause();
      _hideTimer?.cancel();
      if (!_controlsVisible) setState(() => _controlsVisible = true);
    } else {
      await controller.play();
      _showControls();
    }
  }

  Future<void> _seekBy(int seconds, {String? feedback}) async {
    final controller = _controller;
    if (controller == null) return;
    final value = controller.value;
    final target = value.position + Duration(seconds: seconds);
    final upper = value.duration > Duration.zero ? value.duration : target;
    final clamped = target < Duration.zero
        ? Duration.zero
        : (target > upper ? upper : target);
    await controller.seekTo(clamped);
    if (!mounted) return;
    if (feedback != null && seconds != 0) {
      _showSeekFeedback(forward: seconds > 0, label: feedback);
    }
    _showControls();
  }

  void _showSeekFeedback({required bool forward, required String label}) {
    _feedbackTimer?.cancel();
    setState(() {
      _seekFeedback = (
        icon: forward ? Icons.fast_forward_rounded : Icons.fast_rewind_rounded,
        label: label,
        forward: forward,
      );
    });
    _feedbackTimer = Timer(const Duration(milliseconds: 700), () {
      if (!mounted) return;
      setState(() {
        _seekFeedback = null;
        _cumulativeSeekDelta = 0;
        _verticalHudKind = null;
      });
    });
  }

  Future<void> _setSpeed(double speed) async {
    setState(() => _speed = speed);
    unawaited(ref.read(preferencesProvider)?.setDouble(_speedPrefKey, speed));
    await _controller?.setPlaybackSpeed(speed);
    if (!mounted) return;
    _showControls();
  }

  /// `×2` or `×0.75`, matching the reader's speed badge style.
  String _speedLabel(double speed) => '×${shortNumber(speed)}';

  void _setSeekStep(int step) {
    if (!_seekSteps.contains(step) || _seekStep == step) return;
    setState(() => _seekStep = step);
    unawaited(ref.read(preferencesProvider)?.setInt(_seekStepPrefKey, step));
    _showControls();
  }

  void _setFitMode(_VideoFit mode) {
    if (_fitMode == mode) return;
    setState(() => _fitMode = mode);
    unawaited(ref.read(preferencesProvider)?.setString(_fitPrefKey, mode.name));
    _showControls();
  }

  void _setAutoAdvance(bool enabled) {
    setState(() => _autoAdvance = enabled);
    unawaited(
      ref.read(preferencesProvider)?.setBool(_autoAdvancePrefKey, enabled),
    );
    if (!enabled) {
      _autoAdvanceTimer?.cancel();
      _autoAdvanceTimer = null;
      if (_autoAdvanceLeft != 0) setState(() => _autoAdvanceLeft = 0);
    } else {
      final value = _controller?.value;
      if (value != null && value.isCompleted && !value.isPlaying) {
        _maybeStartAutoAdvance();
      }
    }
    _showControls();
  }

  void _setRotationLocked(bool locked) {
    setState(() => _rotationLocked = locked);
    unawaited(
      ref.read(preferencesProvider)?.setBool(_rotationLockPrefKey, locked),
    );
    if (_fullscreen) unawaited(_applyOrientations());
    _showControls();
  }

  int get _currentSeconds => _controller?.value.position.inSeconds ?? 0;

  SharedPreferences? get _prefs => ref.read(preferencesProvider);

  String _qualityLabel(AppLocalizations l10n, String id) => switch (id) {
    '1080' => l10n.watchQuality1080,
    '720' => l10n.watchQuality720,
    '480' => l10n.watchQuality480,
    '360' => l10n.watchQuality360,
    _ => l10n.watchQualityAuto,
  };

  void _setQuality(String quality) {
    if (!WatchQuality.values.contains(quality) || _qualityPref == quality) {
      return;
    }
    setState(() => _qualityPref = quality);
    unawaited(_prefs?.setString(WatchStore.qualityKey, quality));
    _showControls();
  }

  void _setGestures(WatchGestureSettings next) {
    setState(() => _gestures = next);
    final prefs = _prefs;
    unawaited(
      prefs?.setBool(WatchStore.gestureDoubleTapKey, next.doubleTapSeek),
    );
    unawaited(prefs?.setBool(WatchStore.gestureSwipeSeekKey, next.swipeSeek));
    unawaited(
      prefs?.setBool(
        WatchStore.gestureSwipeBrightnessKey,
        next.swipeBrightness,
      ),
    );
    unawaited(
      prefs?.setDouble(WatchStore.gestureSensitivityKey, next.sensitivity),
    );
    _showControls();
  }

  void _setStatsOverlay(bool enabled) {
    if (_statsOverlay == enabled) return;
    setState(() => _statsOverlay = enabled);
    unawaited(_prefs?.setBool(WatchStore.statsKey, enabled));
    if (enabled) {
      _startStatsTimer();
    } else {
      _statsTimer?.cancel();
      _statsTimer = null;
    }
    _showControls();
  }

  void _startStatsTimer() {
    _statsTimer?.cancel();
    if (!_statsOverlay) return;
    _statsTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted && _statsOverlay) setState(() {});
    });
  }

  void _setPointA() {
    setState(() {
      _loopA = _currentSeconds;
      final b = _loopB;
      if (b != null && b <= _loopA!) _loopB = null;
    });
    _showControls();
  }

  void _setPointB() {
    final b = _currentSeconds;
    final a = _loopA;
    if (a == null || b <= a) {
      final l10n = AppLocalizations.of(context);
      _showSeekFeedback(forward: true, label: l10n.watchSetAFirst);
      _showControls();
      return;
    }
    setState(() => _loopB = b);
    _showControls();
  }

  void _clearLoop() {
    if (_loopA == null && _loopB == null) return;
    setState(() {
      _loopA = null;
      _loopB = null;
      _looping = false;
    });
    _showControls();
  }

  void _saveSkipPoints(WatchSkipPoints next) {
    setState(() {
      _skipPoints = next;
      _activeSkip = null;
    });
    unawaited(WatchStore.writeSkipPoints(_prefs, widget.data.unit.id, next));
    _showControls();
  }

  void _setSkipAuto(bool enabled) {
    setState(() {
      _skipAuto = enabled;
      _activeSkip = null;
    });
    unawaited(WatchStore.writeSkipAuto(_prefs, widget.data.unit.id, enabled));
    _showControls();
  }

  Future<void> _minimizePlayer() async {
    if (_minimized) return;
    if (_fullscreen) {
      setState(() => _fullscreen = false);
      await _applyOrientations();
      if (!mounted) return;
    }
    _hideTimer?.cancel();
    setState(() {
      _minimized = true;
      _controlsVisible = false;
    });
  }

  void _restorePlayer() {
    if (!_minimized) return;
    setState(() {
      _minimized = false;
      _controlsVisible = true;
    });
    _scheduleHide();
  }

  Future<void> _seekToSeconds(int seconds) async {
    final controller = _controller;
    if (controller == null) return;
    final duration = controller.value.duration;
    final target = Duration(seconds: seconds);
    final clamped = target > duration && duration > Duration.zero
        ? duration
        : (target < Duration.zero ? Duration.zero : target);
    await controller.seekTo(clamped);
    if (!mounted) return;
    _showControls();
  }

  Future<String?> _promptNote({
    required String title,
    required String fieldLabel,
    required String hint,
    required Key saveKey,
    required Key fieldKey,
  }) async {
    final text = TextEditingController();
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => Theme(
        data: theme,
        child: AlertDialog(
          title: Text(title),
          content: TextField(
            key: fieldKey,
            controller: text,
            autofocus: true,
            maxLength: 120,
            textInputAction: TextInputAction.done,
            onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
            decoration: InputDecoration(
              labelText: fieldLabel,
              hintText: hint,
              counterText: '',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              key: saveKey,
              onPressed: () => Navigator.of(dialogContext).pop(text.text),
              child: Text(l10n.save),
            ),
          ],
        ),
      ),
    );
    text.dispose();
    return result;
  }

  Future<void> _promptAddMarker() async {
    final l10n = AppLocalizations.of(context);
    final seconds = _currentSeconds;
    final label = await _promptNote(
      title: l10n.watchAddMarker,
      fieldLabel: l10n.watchMarkerLabel,
      hint: l10n.watchMarkerDefault,
      saveKey: const ValueKey('watch-marker-save'),
      fieldKey: const ValueKey('watch-marker-field'),
    );
    if (label == null || !mounted) return;
    final next = [
      ..._markers.where((marker) => marker.seconds != seconds),
      WatchMarker(seconds: seconds, label: label.trim()),
    ]..sort((a, b) => a.seconds.compareTo(b.seconds));
    setState(() => _markers = next);
    unawaited(WatchStore.writeMarkers(_prefs, widget.data.unit.id, next));
    _showControls();
  }

  void _removeMarker(int seconds) {
    final next = _markers.where((m) => m.seconds != seconds).toList();
    setState(() => _markers = next);
    unawaited(WatchStore.writeMarkers(_prefs, widget.data.unit.id, next));
  }

  Future<void> _promptAddBookmark() async {
    final l10n = AppLocalizations.of(context);
    final seconds = _currentSeconds;
    final note = await _promptNote(
      title: l10n.watchAddBookmark,
      fieldLabel: l10n.watchBookmarkNote,
      hint: l10n.watchNoteHint,
      saveKey: const ValueKey('watch-bookmark-save'),
      fieldKey: const ValueKey('watch-bookmark-note-field'),
    );
    if (note == null || !mounted) return;
    final next = [
      ..._bookmarks.where((bookmark) => bookmark.seconds != seconds),
      WatchBookmark(seconds: seconds, note: note.trim()),
    ]..sort((a, b) => a.seconds.compareTo(b.seconds));
    setState(() => _bookmarks = next);
    unawaited(WatchStore.writeBookmarks(_prefs, widget.data.unit.id, next));
    _showControls();
  }

  void _removeBookmark(int seconds) {
    final next = _bookmarks.where((b) => b.seconds != seconds).toList();
    setState(() => _bookmarks = next);
    unawaited(WatchStore.writeBookmarks(_prefs, widget.data.unit.id, next));
  }

  MediaUnit? _recommendedUnit() {
    final units = widget.data.units;
    if (units.length <= 1) return null;
    final next = _nextUnit;
    if (next != null) return next;
    for (final unit in units) {
      if (unit.id == widget.data.unit.id) continue;
      final row = _unitProgress[unit.id];
      if (row == null || !row.completed) return unit;
    }
    for (final unit in units) {
      if (unit.id != widget.data.unit.id) return unit;
    }
    return null;
  }

  List<MediaUnit> _nextUpUnits() {
    final units = widget.data.units;
    if (units.length <= 1) return const [];
    final index = units.indexWhere((unit) => unit.id == widget.data.unit.id);
    if (index < 0) return units;
    return [...units.skip(index + 1), ...units.take(index)];
  }

  void _maybeStartAutoAdvance() {
    if (!_autoAdvance || _autoAdvanceTimer != null) return;
    final next = _nextUnit;
    if (next == null) return;
    _autoAdvanceLeft = _autoAdvanceSeconds;
    _autoAdvanceTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final left = _autoAdvanceLeft - 1;
      if (left <= 0) {
        timer.cancel();
        _autoAdvanceTimer = null;
        _autoAdvanceLeft = 0;
        _openEpisode(next);
        return;
      }
      setState(() => _autoAdvanceLeft = left);
    });
    setState(() {});
  }

  void _cancelAutoAdvance() {
    if (_autoAdvanceTimer == null && _autoAdvanceLeft == 0) return;
    _autoAdvanceTimer?.cancel();
    _autoAdvanceTimer = null;
    if (!mounted) return;
    setState(() => _autoAdvanceLeft = 0);
  }

  void _setSleepTimer(int? minutes) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    if (minutes == null || minutes <= 0) {
      setState(() {
        _sleepMinutes = null;
        _sleepRemaining = null;
      });
      _showControls();
      return;
    }
    setState(() {
      _sleepMinutes = minutes;
      _sleepRemaining = Duration(minutes: minutes);
    });
    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final remaining =
          (_sleepRemaining ?? Duration.zero) - const Duration(seconds: 1);
      if (remaining <= Duration.zero) {
        timer.cancel();
        _sleepTimer = null;
        setState(() {
          _sleepMinutes = null;
          _sleepRemaining = null;
        });
        unawaited(_pauseForSleep());
        return;
      }
      setState(() => _sleepRemaining = remaining);
    });
    _showControls();
  }

  Future<void> _pauseForSleep() async {
    final controller = _controller;
    if (controller == null) return;
    try {
      if (controller.value.isPlaying) await controller.pause();
    } catch (_) {
      // The player reports its own errors; the timer is already cleared.
    }
    if (!mounted) return;
    _showControls();
  }

  void _lockControls() {
    _hideTimer?.cancel();
    setState(() {
      _locked = true;
      _controlsVisible = false;
    });
  }

  void _unlockControls() {
    if (!_locked) return;
    setState(() {
      _locked = false;
      _controlsVisible = true;
    });
    _scheduleHide();
  }

  String _fitLabel(AppLocalizations l10n, _VideoFit mode) => switch (mode) {
    _VideoFit.contain => l10n.watchFitContain,
    _VideoFit.cover => l10n.watchFitCover,
    _VideoFit.stretch => l10n.watchFitStretch,
  };

  MediaUnit? get _nextUnit {
    final units = widget.data.units;
    final index = units.indexWhere((unit) => unit.id == widget.data.unit.id);
    if (index < 0 || index + 1 >= units.length) return null;
    return units[index + 1];
  }

  Future<void> _toggleFullscreen() async {
    final next = !_fullscreen;
    setState(() => _fullscreen = next);
    await _applyOrientations();
    if (!mounted) return;
    _showControls();
  }

  Future<void> _applyOrientations() async {
    if (_fullscreen) {
      await SystemChrome.setPreferredOrientations(
        _rotationLocked
            ? const [DeviceOrientation.landscapeLeft]
            : const [
                DeviceOrientation.landscapeLeft,
                DeviceOrientation.landscapeRight,
              ],
      );
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      await SystemChrome.setPreferredOrientations(const []);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }

  Future<void> _handleBack() async {
    if (_minimized) {
      _restorePlayer();
      return;
    }
    if (_fullscreen) {
      await _toggleFullscreen();
      return;
    }
    _leave(context);
  }

  Future<void> _showMarkers() async {
    if (_markersSheetOpen || _locked || _minimized) return;
    _markersSheetOpen = true;
    _hideTimer?.cancel();
    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: false,
        backgroundColor: Theme.of(context).colorScheme.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(BestRadius.sheet),
          ),
        ),
        builder: (sheetContext) => StatefulBuilder(
          builder: (sheetContext, setSheetState) => WatchMarkersPanel(
            markers: _markers,
            bookmarks: _bookmarks,
            onAddMarker: () async {
              await _promptAddMarker();
              if (sheetContext.mounted) setSheetState(() {});
            },
            onJump: (seconds) {
              Navigator.of(sheetContext).pop();
              unawaited(_seekToSeconds(seconds));
            },
            onRemoveMarker: (seconds) {
              _removeMarker(seconds);
              setSheetState(() {});
            },
            onAddBookmark: () async {
              await _promptAddBookmark();
              if (sheetContext.mounted) setSheetState(() {});
            },
            onRemoveBookmark: (seconds) {
              _removeBookmark(seconds);
              setSheetState(() {});
            },
          ),
        ),
      );
    } catch (_) {
      // A dismissed sheet must never leave controls hidden.
    } finally {
      _markersSheetOpen = false;
      if (mounted) _showControls();
    }
  }

  Future<void> _showEpisodes() async {
    if (_episodeSheetOpen || _openingEpisode || widget.data.units.isEmpty) {
      return;
    }
    final controller = _controller;
    if (controller == null) return;
    final wasPlaying = controller.value.isPlaying;
    _episodeSheetOpen = true;
    _hideTimer?.cancel();
    try {
      if (wasPlaying) await controller.pause();
      if (!mounted) return;
      _saveFinal();
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: false,
        backgroundColor: Theme.of(context).colorScheme.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(BestRadius.sheet),
          ),
        ),
        builder: (sheetContext) => ChapterListSheet(
          units: widget.data.units,
          currentUnitId: widget.data.unit.id,
          workTitle: widget.data.media.displayTitle,
          onSelected: (unit) {
            Navigator.of(sheetContext).pop();
            _openEpisode(unit);
          },
        ),
      );
    } catch (_) {
      // A player command failure must not leave a hidden modal or lock controls.
    } finally {
      _episodeSheetOpen = false;
      if (mounted && !_openingEpisode) {
        if (wasPlaying &&
            identical(controller, _controller) &&
            ModalRoute.of(context)?.isCurrent != false &&
            (WidgetsBinding.instance.lifecycleState == null ||
                WidgetsBinding.instance.lifecycleState ==
                    AppLifecycleState.resumed)) {
          try {
            await controller.play();
          } catch (_) {
            /* The player reports its error. */
          }
        }
        if (mounted) _showControls();
      }
    }
  }

  void _openEpisode(MediaUnit unit) {
    if (!mounted || _openingEpisode || unit.id == widget.data.unit.id) return;
    _openingEpisode = true;
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _autoAdvanceTimer?.cancel();
    _autoAdvanceTimer = null;
    _saveFinal();
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.pushReplacement(Routes.watchOf(widget.data.media, unit));
    } else {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => WatchScreen(
            sourceId: widget.data.media.ref.sourceId,
            url: widget.data.media.ref.url,
            unitUrl: unit.url,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final controller = _controller;

    return PopScope(
      canPop: !_fullscreen && !_minimized,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_minimized) {
          _restorePlayer();
        } else if (_fullscreen) {
          unawaited(_toggleFullscreen());
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: controller == null
            ? _loading(l10n)
            : ValueListenableBuilder<VideoPlayerValue>(
                valueListenable: controller,
                builder: (context, value, child) {
                  if (_error != null) return _errorView(l10n);
                  if (!_ready || !value.isInitialized) return _loading(l10n);
                  if (_minimized) {
                    return _minimizedView(context, l10n, controller, value);
                  }

                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      _videoSurface(controller, value),
                      if (_brightness < 1)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: ColoredBox(
                              color: Colors.black.withValues(
                                alpha: (1 - _brightness) * 0.85,
                              ),
                            ),
                          ),
                        ),
                      if (value.isBuffering)
                        const Center(
                          child: CircularProgressIndicator(
                            color: Colors.white70,
                          ),
                        ),
                      LayoutBuilder(
                        builder: (context, constraints) => GestureDetector(
                          key: const ValueKey('watch-gesture-surface'),
                          behavior: HitTestBehavior.opaque,
                          onTap: _toggleControls,
                          onDoubleTapDown: _gestures.doubleTapSeek
                              ? (details) =>
                                    _doubleTapPosition = details.localPosition
                              : null,
                          onDoubleTap: _gestures.doubleTapSeek
                              ? () {
                                  final position = _doubleTapPosition;
                                  _doubleTapPosition = null;
                                  if (position == null) return;
                                  final backward =
                                      position.dx < constraints.maxWidth / 2;
                                  final step = _seekStep;
                                  final delta = backward ? -step : step;
                                  final sameDir =
                                      (_cumulativeSeekDelta >= 0 &&
                                          delta >= 0) ||
                                      (_cumulativeSeekDelta <= 0 && delta <= 0);
                                  _cumulativeSeekDelta = sameDir
                                      ? _cumulativeSeekDelta + delta
                                      : delta;
                                  final absTotal = _cumulativeSeekDelta.abs();
                                  final label = absTotal > step
                                      ? (delta > 0
                                            ? '+${absTotal}s'
                                            : '-${absTotal}s')
                                      : (backward
                                            ? l10n.skipBackSeconds(step)
                                            : l10n.skipForwardSeconds(step));
                                  BestHaptics.action();
                                  unawaited(_seekBy(delta, feedback: label));
                                }
                              : null,
                          onLongPressStart: _ready
                              ? (_) {
                                  _preHoldSpeed = _speed;
                                  setState(() => _holding2x = true);
                                  BestHaptics.action();
                                  unawaited(_controller?.setPlaybackSpeed(2.0));
                                }
                              : null,
                          onLongPressEnd: _ready
                              ? (_) {
                                  final restore = _preHoldSpeed ?? 1.0;
                                  _preHoldSpeed = null;
                                  setState(() => _holding2x = false);
                                  unawaited(
                                    _controller?.setPlaybackSpeed(restore),
                                  );
                                }
                              : null,
                          onHorizontalDragStart: _gestures.swipeSeek
                              ? (_) {
                                  _hideTimer?.cancel();
                                  _swipeDx = 0;
                                  _swipePreviewSeconds = 0;
                                  _swipePreviewing = true;
                                }
                              : null,
                          onHorizontalDragUpdate: _gestures.swipeSeek
                              ? (details) {
                                  final width = constraints.maxWidth;
                                  if (width <= 0) return;
                                  _swipeDx += details.delta.dx;
                                  final seconds =
                                      (_swipeDx /
                                              width *
                                              2 *
                                              _seekStep *
                                              _gestures.sensitivity)
                                          .round();
                                  if (seconds == _swipePreviewSeconds) return;
                                  _swipePreviewSeconds = seconds;
                                  _feedbackTimer?.cancel();
                                  setState(() {
                                    _seekFeedback = seconds == 0
                                        ? null
                                        : (
                                            icon: seconds > 0
                                                ? Icons.fast_forward_rounded
                                                : Icons.fast_rewind_rounded,
                                            label: seconds > 0
                                                ? l10n.skipForwardSeconds(
                                                    seconds,
                                                  )
                                                : l10n.skipBackSeconds(
                                                    -seconds,
                                                  ),
                                            forward: seconds > 0,
                                          );
                                  });
                                }
                              : null,
                          onHorizontalDragEnd: _gestures.swipeSeek
                              ? (_) {
                                  final seconds = _swipePreviewSeconds;
                                  _swipeDx = 0;
                                  _swipePreviewSeconds = 0;
                                  final wasPreviewing = _swipePreviewing;
                                  _swipePreviewing = false;
                                  if (!wasPreviewing) return;
                                  if (seconds == 0) {
                                    setState(() => _seekFeedback = null);
                                    _showControls();
                                    return;
                                  }
                                  unawaited(
                                    _seekBy(
                                      seconds,
                                      feedback: seconds > 0
                                          ? l10n.skipForwardSeconds(seconds)
                                          : l10n.skipBackSeconds(-seconds),
                                    ),
                                  );
                                }
                              : null,
                          onVerticalDragUpdate: _gestures.swipeBrightness
                              ? (details) {
                                  final height = constraints.maxHeight;
                                  if (height <= 0) return;
                                  final isRightSide =
                                      details.localPosition.dx >=
                                      constraints.maxWidth / 2;
                                  final delta =
                                      -details.delta.dy /
                                      height *
                                      _gestures.sensitivity;
                                  _feedbackTimer?.cancel();
                                  if (isRightSide) {
                                    final nextVol = (_volumeVisual + delta)
                                        .clamp(0.0, 1.0)
                                        .toDouble();
                                    if (nextVol == _volumeVisual) return;
                                    setState(() {
                                      _volumeVisual = nextVol;
                                      _verticalHudKind = 'volume';
                                    });
                                    unawaited(_controller?.setVolume(nextVol));
                                  } else {
                                    final next = (_brightness + delta)
                                        .clamp(0.25, 1.0)
                                        .toDouble();
                                    if (next == _brightness) return;
                                    setState(() {
                                      _brightness = next;
                                      _verticalHudKind = 'brightness';
                                    });
                                  }
                                }
                              : null,
                          onVerticalDragEnd: _gestures.swipeBrightness
                              ? (_) {
                                  _feedbackTimer?.cancel();
                                  _feedbackTimer = Timer(
                                    const Duration(milliseconds: 700),
                                    () {
                                      if (!mounted) return;
                                      setState(() {
                                        _seekFeedback = null;
                                        _verticalHudKind = null;
                                      });
                                    },
                                  );
                                  _showControls();
                                }
                              : null,
                          child: const SizedBox.expand(),
                        ),
                      ),
                      // Controls sit above the gesture layer: a double-tap
                      // recognizer around them would delay every button tap.
                      AnimatedOpacity(
                        opacity: _controlsVisible ? 1 : 0,
                        duration: const Duration(milliseconds: 180),
                        child: IgnorePointer(
                          ignoring: !_controlsVisible,
                          child: _controls(context, l10n, controller, value),
                        ),
                      ),
                      if (_seekFeedback case final feedback?)
                        IgnorePointer(
                          child: Align(
                            alignment: feedback.forward
                                ? Alignment.centerRight
                                : Alignment.centerLeft,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 28,
                              ),
                              child: DecoratedBox(
                                key: const ValueKey('watch-seek-feedback'),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.62),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 10,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        feedback.icon,
                                        color: Colors.white,
                                        size: 26,
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        feedback.label,
                                        textDirection: autoTextDirection(
                                          feedback.label,
                                          Directionality.of(context),
                                        ),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (_subtitleText != null)
                        _SubtitleOverlay(
                          text: _subtitleText!,
                          bottom: _controlsVisible
                              ? (widget.data.units.length > 1 ? 164 : 96)
                              : 26,
                        ),
                      if (_sleepRemaining case final remaining?)
                        Positioned(
                          top: MediaQuery.paddingOf(context).top + 58,
                          right: 12,
                          child: IgnorePointer(
                            child: DecoratedBox(
                              key: const ValueKey('watch-sleep-chip'),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.62),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.bedtime_outlined,
                                      color: Colors.white,
                                      size: 14,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      l10n.sleepTimerRemaining(
                                        formatClock(remaining.inSeconds),
                                      ),
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (_statsOverlay)
                        Positioned(
                          top: MediaQuery.paddingOf(context).top + 58,
                          left: 12,
                          child: _statsPanel(l10n, value),
                        ),
                      if (_holding2x)
                        Positioned(
                          top: MediaQuery.paddingOf(context).top + 18,
                          left: 0,
                          right: 0,
                          child: IgnorePointer(
                            child: Center(
                              child: DecoratedBox(
                                key: const ValueKey('watch-hold-2x-pill'),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.72),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.22),
                                    width: 0.8,
                                  ),
                                ),
                                child: const Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 6,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.fast_forward_rounded,
                                        color: Colors.white,
                                        size: 16,
                                      ),
                                      SizedBox(width: 6),
                                      Text(
                                        '2.0×',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontFamily: BestFontFamily.mono,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                          fontFeatures: BestType.tabularFigures,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (_verticalHudKind case final kind?)
                        IgnorePointer(
                          child: Align(
                            alignment: kind == 'brightness'
                                ? Alignment.centerLeft
                                : Alignment.centerRight,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 28,
                              ),
                              child: DecoratedBox(
                                key: ValueKey('watch-vertical-hud-$kind'),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.68),
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.16),
                                    width: 0.8,
                                  ),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 14,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        kind == 'brightness'
                                            ? Icons.brightness_6_rounded
                                            : _volumeVisual <= 0.01
                                            ? Icons.volume_off_rounded
                                            : Icons.volume_up_rounded,
                                        color: Colors.white,
                                        size: 20,
                                      ),
                                      const SizedBox(height: 10),
                                      SizedBox(
                                        width: 4,
                                        height: 96,
                                        child: RotatedBox(
                                          quarterTurns: 3,
                                          child: LinearProgressIndicator(
                                            value: kind == 'brightness'
                                                ? _brightness
                                                : _volumeVisual,
                                            backgroundColor: Colors.white
                                                .withValues(alpha: 0.22),
                                            valueColor:
                                                const AlwaysStoppedAnimation<
                                                  Color
                                                >(Colors.white),
                                            borderRadius: BorderRadius.circular(
                                              4,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        '${((kind == 'brightness' ? _brightness : _volumeVisual) * 100).round()}%',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontFamily: BestFontFamily.mono,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          fontFeatures: BestType.tabularFigures,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (_activeSkip == null &&
                          !_locked &&
                          value.duration.inSeconds > 180 &&
                          value.position.inSeconds < 180)
                        Positioned(
                          right: 16,
                          bottom: _controlsVisible
                              ? (widget.data.units.length > 1 ? 226 : 156)
                              : 32,
                          child: SafeArea(
                            child: DecoratedBox(
                              key: const ValueKey('watch-skip-op-pill'),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.62),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.24),
                                  width: 0.9,
                                ),
                              ),
                              child: Material(
                                color: Colors.transparent,
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: () {
                                    BestHaptics.action();
                                    unawaited(_seekBy(85, feedback: '+85s'));
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 8,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          Localizations.localeOf(context)
                                                      .languageCode ==
                                                  'ar'
                                              ? 'تخطي المقدمة (+85ث)'
                                              : 'Skip OP (+85s)',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            fontFeatures:
                                                BestType.tabularFigures,
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        const Icon(
                                          Icons.skip_next_rounded,
                                          color: Colors.white,
                                          size: 16,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (_activeSkip case final skip?)
                        Positioned(
                          right: 16,
                          bottom: _controlsVisible
                              ? (widget.data.units.length > 1 ? 226 : 156)
                              : 32,
                          child: SafeArea(
                            child: WatchSkipButton(
                              key: ValueKey(
                                skip == 0
                                    ? 'watch-skip-intro'
                                    : 'watch-skip-outro',
                              ),
                              label: skip == 0
                                  ? l10n.watchSkipIntro
                                  : l10n.watchSkipOutro,
                              onPressed: () => unawaited(_skipActive()),
                            ),
                          ),
                        ),
                      if (_loopA != null || _loopB != null)
                        Positioned(
                          top:
                              MediaQuery.paddingOf(context).top +
                              (_statsOverlay ? 232 : 58),
                          left: 12,
                          child: IgnorePointer(
                            child: DecoratedBox(
                              key: const ValueKey('watch-ab-chip'),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.62),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.repeat_rounded,
                                      color: Colors.white,
                                      size: 14,
                                    ),
                                    const SizedBox(width: 6),
                                    Directionality(
                                      textDirection: TextDirection.ltr,
                                      child: Text(
                                        'A ${_loopA == null ? '--:--' : formatClock(_loopA!)}'
                                        '  B ${_loopB == null ? '--:--' : formatClock(_loopB!)}',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          fontFeatures: [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (_locked)
                        Positioned.fill(
                          child: Stack(
                            key: const ValueKey('watch-lock-overlay'),
                            children: [
                              const Positioned.fill(
                                child: ModalBarrier(
                                  dismissible: false,
                                  color: Color(0x8C000000),
                                ),
                              ),
                              Center(
                                child: TextButton(
                                  key: const ValueKey('watch-unlock-button'),
                                  onPressed: _unlockControls,
                                  style: TextButton.styleFrom(
                                    foregroundColor: Colors.white,
                                    backgroundColor: const Color(0xB8000000),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 18,
                                      vertical: 12,
                                    ),
                                    shape: const StadiumBorder(),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.lock_outline,
                                        color: Colors.white,
                                        size: 20,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        l10n.watchUnlockHint,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
      ),
    );
  }

  Widget _statsPanel(AppLocalizations l10n, VideoPlayerValue value) {
    final size = value.size;
    final resolution = size.width > 0 && size.height > 0
        ? '${size.width.round()}×${size.height.round()}'
        : l10n.watchNotReported;
    final buffered = value.buffered;
    final bufferText = buffered.isEmpty
        ? l10n.watchNotReported
        : '${formatClock(buffered.first.start.inSeconds)}–'
              '${formatClock(buffered.last.end.inSeconds)}';
    return WatchStatsOverlay(
      resolution: resolution,
      frameRate: l10n.watchNotReported,
      buffering: l10n.watchSeekStepSeconds(_liveBuffering.inSeconds),
      speed: _speedLabel(_speed),
      buffer: bufferText,
      position:
          '${formatClock(value.position.inSeconds)} / '
          '${formatClock(value.duration.inSeconds)}',
      fit: _fitLabel(l10n, _fitMode),
    );
  }

  Widget _miniVideo(VideoPlayerController controller, VideoPlayerValue value) {
    final ratio = value.aspectRatio > 0
        ? value.aspectRatio
        : (value.size.height > 0
              ? value.size.width / value.size.height
              : 16 / 9);
    final width = value.size.width > 0 ? value.size.width : ratio * 1080;
    final height = value.size.height > 0 ? value.size.height : 1080.0;
    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: width,
          height: height,
          child: VideoPlayer(controller),
        ),
      ),
    );
  }

  Widget _miniEpisodeTile(MediaUnit unit, AppLocalizations l10n) {
    final row = _unitProgress[unit.id];
    final fraction = row?.fraction ?? 0;
    final completed = row?.completed ?? false;
    final title = unitTitle(l10n, unit);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(BestRadius.sm),
        child: InkWell(
          key: ValueKey('watch-mini-episode-${unit.id}'),
          borderRadius: BorderRadius.circular(BestRadius.sm),
          onTap: () => _openEpisode(unit),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Row(
              children: [
                SizedBox(
                  width: 68,
                  height: 42,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(BestRadius.xs + 1),
                    child: BestCover(
                      title: widget.data.media.displayTitle,
                      url: widget.data.media.coverUrl,
                      radius: 0,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textDirection: autoTextDirection(
                          title,
                          Directionality.of(context),
                        ),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(
                          value: completed ? 1 : fraction.clamp(0.0, 1.0),
                          minHeight: 3,
                          backgroundColor: Colors.white24,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            completed ? Colors.white70 : BestColors.jade,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: Colors.white54,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _minimizedView(
    BuildContext context,
    AppLocalizations l10n,
    VideoPlayerController controller,
    VideoPlayerValue value,
  ) {
    final media = widget.data.media;
    final nextUp = _nextUpUnits();
    final recommended = _recommendedUnit();
    return Stack(
      fit: StackFit.expand,
      children: [
        BestBackdrop(
          title: media.displayTitle,
          url: media.coverUrl,
          blur: 30,
          opacity: 0.32,
        ),
        ColoredBox(color: Colors.black.withValues(alpha: 0.62)),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: l10n.watchRestorePlayer,
                      onPressed: _restorePlayer,
                      icon: const Icon(Icons.arrow_back, color: Colors.white),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            media.displayTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textDirection: autoTextDirection(
                              media.displayTitle,
                              Directionality.of(context),
                            ),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            unitTitle(l10n, widget.data.unit),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white60,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: l10n.watchRestorePlayer,
                      onPressed: _restorePlayer,
                      icon: const Icon(Icons.open_in_full, color: Colors.white),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(
                      Icons.picture_in_picture_alt,
                      size: 15,
                      color: Colors.white60,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        l10n.watchMiniPlayerHint,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.only(bottom: 190),
                    children: [
                      if (recommended != null) ...[
                        Text(
                          l10n.watchRecommended,
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.4,
                          ),
                        ),
                        const SizedBox(height: 6),
                        _miniEpisodeTile(recommended, l10n),
                        const SizedBox(height: 10),
                      ],
                      if (nextUp.isNotEmpty) ...[
                        Text(
                          l10n.watchUpNext,
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.4,
                          ),
                        ),
                        const SizedBox(height: 6),
                        for (final unit in nextUp) _miniEpisodeTile(unit, l10n),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned.fill(
          child: WatchMiniPlayer(
            video: _miniVideo(controller, value),
            title: media.displayTitle,
            isPlaying: value.isPlaying,
            onPlayPause: () => unawaited(_togglePlay()),
            onRestore: _restorePlayer,
            onClose: () => _leave(context),
          ),
        ),
      ],
    );
  }

  Widget _videoSurface(
    VideoPlayerController controller,
    VideoPlayerValue value,
  ) {
    final ratio = value.aspectRatio > 0
        ? value.aspectRatio
        : (value.size.height > 0
              ? value.size.width / value.size.height
              : 16 / 9);
    final width = value.size.width > 0 ? value.size.width : ratio * 1080;
    final height = value.size.height > 0 ? value.size.height : 1080.0;
    switch (_fitMode) {
      case _VideoFit.contain:
        return KeyedSubtree(
          key: const ValueKey('watch-fit-contain'),
          child: Center(
            child: AspectRatio(
              aspectRatio: ratio,
              child: VideoPlayer(controller),
            ),
          ),
        );
      case _VideoFit.cover:
        return KeyedSubtree(
          key: const ValueKey('watch-fit-cover'),
          child: ClipRect(
            child: FittedBox(
              fit: BoxFit.cover,
              child: SizedBox(
                width: width,
                height: height,
                child: VideoPlayer(controller),
              ),
            ),
          ),
        );
      case _VideoFit.stretch:
        return KeyedSubtree(
          key: const ValueKey('watch-fit-stretch'),
          child: SizedBox.expand(
            child: FittedBox(
              fit: BoxFit.fill,
              child: SizedBox(
                width: width,
                height: height,
                child: VideoPlayer(controller),
              ),
            ),
          ),
        );
    }
  }

  Future<void> _showOptions() async {
    if (_optionsSheetOpen || _locked) return;
    _optionsSheetOpen = true;
    _hideTimer?.cancel();
    try {
      await showModalBottomSheet<void>(
        context: context,
        useSafeArea: true,
        showDragHandle: false,
        backgroundColor: Theme.of(context).colorScheme.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(BestRadius.sheet),
          ),
        ),
        builder: (sheetContext) => StatefulBuilder(
          builder: (sheetContext, setSheetState) =>
              _optionsSheet(sheetContext, setSheetState),
        ),
      );
    } catch (_) {
      // A dismissed options sheet must not leave controls hidden.
    } finally {
      _optionsSheetOpen = false;
      if (mounted) _showControls();
    }
  }

  Widget _optionsLabel(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 8),
    child: Text(
      text,
      style: TextStyle(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontSize: 12,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.4,
      ),
    ),
  );

  Widget _optionsSheet(BuildContext context, StateSetter setSheetState) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final padding = MediaQuery.paddingOf(context);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 14, 20, padding.bottom + 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.watchOptions,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          _optionsLabel(context, l10n.watchSeekStep),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final step in _seekSteps)
                ChoiceChip(
                  key: ValueKey('watch-seek-step-$step'),
                  label: Text(l10n.watchSeekStepSeconds(step)),
                  selected: _seekStep == step,
                  onSelected: (_) {
                    _setSeekStep(step);
                    setSheetState(() {});
                  },
                ),
            ],
          ),
          _optionsLabel(context, l10n.sleepTimer),
          if (_sleepRemaining case final remaining?)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                l10n.sleepTimerRemaining(formatClock(remaining.inSeconds)),
                key: const ValueKey('watch-sleep-remaining'),
                style: TextStyle(
                  color: theme.colorScheme.primary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                key: const ValueKey('watch-sleep-off'),
                label: Text(l10n.sleepTimerOff),
                selected: _sleepMinutes == null,
                onSelected: (_) {
                  _setSleepTimer(null);
                  setSheetState(() {});
                },
              ),
              for (final minutes in _sleepChoices)
                ChoiceChip(
                  key: ValueKey('watch-sleep-$minutes'),
                  label: Text('$minutes ${l10n.menuMinutes}'),
                  selected: _sleepMinutes == minutes,
                  onSelected: (_) {
                    _setSleepTimer(minutes);
                    setSheetState(() {});
                  },
                ),
            ],
          ),
          _optionsLabel(context, l10n.watchFit),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final mode in _VideoFit.values)
                ChoiceChip(
                  key: ValueKey('watch-fit-option-${mode.name}'),
                  label: Text(_fitLabel(l10n, mode)),
                  selected: _fitMode == mode,
                  onSelected: (_) {
                    _setFitMode(mode);
                    setSheetState(() {});
                  },
                ),
            ],
          ),
          const SizedBox(height: 10),
          SwitchListTile(
            key: const ValueKey('watch-auto-advance'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(l10n.watchAutoAdvance),
            value: _autoAdvance,
            onChanged: (enabled) {
              _setAutoAdvance(enabled);
              setSheetState(() {});
            },
          ),
          SwitchListTile(
            key: const ValueKey('watch-rotation-lock'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(l10n.watchRotationLock),
            value: _rotationLocked,
            onChanged: (locked) {
              _setRotationLocked(locked);
              setSheetState(() {});
            },
          ),
          _optionsLabel(context, l10n.watchQuality),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final quality in WatchQuality.values)
                ChoiceChip(
                  key: ValueKey('watch-quality-$quality'),
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_qualityLabel(l10n, quality)),
                      if (_qualityPref == quality) ...[
                        const SizedBox(width: 4),
                        Icon(
                          Icons.check,
                          size: 14,
                          color: theme.colorScheme.primary,
                        ),
                      ],
                    ],
                  ),
                  selected: _qualityPref == quality,
                  onSelected: (_) {
                    _setQuality(quality);
                    setSheetState(() {});
                  },
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            l10n.watchQualityNote,
            style: TextStyle(
              color: theme.colorScheme.onSurfaceVariant,
              fontSize: 11.5,
              height: 1.4,
            ),
          ),
          _optionsLabel(context, l10n.watchAbLoop),
          Text(
            l10n.watchAbLoopHint,
            style: TextStyle(
              color: theme.colorScheme.onSurfaceVariant,
              fontSize: 11.5,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                key: const ValueKey('watch-set-a'),
                onPressed: () {
                  _setPointA();
                  setSheetState(() {});
                },
                icon: const Icon(Icons.first_page, size: 18),
                label: Text(l10n.watchSetPointA),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 48),
                ),
              ),
              OutlinedButton.icon(
                key: const ValueKey('watch-set-b'),
                onPressed: () {
                  _setPointB();
                  setSheetState(() {});
                },
                icon: const Icon(Icons.last_page, size: 18),
                label: Text(l10n.watchSetPointB),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 48),
                ),
              ),
              TextButton.icon(
                key: const ValueKey('watch-clear-ab'),
                onPressed: _loopA == null && _loopB == null
                    ? null
                    : () {
                        _clearLoop();
                        setSheetState(() {});
                      },
                icon: const Icon(Icons.repeat, size: 18),
                label: Text(l10n.watchClearAb),
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              '${l10n.watchPointA} '
              '${_loopA == null ? '--:--' : formatClock(_loopA!)}   '
              '${l10n.watchPointB} '
              '${_loopB == null ? '--:--' : formatClock(_loopB!)}',
              key: const ValueKey('watch-ab-values'),
              style: TextStyle(
                color: theme.colorScheme.onSurfaceVariant,
                fontSize: 12,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          _optionsLabel(context, l10n.watchSkipPoints),
          Text(
            l10n.watchSkipHint,
            style: TextStyle(
              color: theme.colorScheme.onSurfaceVariant,
              fontSize: 11.5,
              height: 1.4,
            ),
          ),
          SwitchListTile(
            key: const ValueKey('watch-skip-auto'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(l10n.watchSkipAuto),
            value: _skipAuto,
            onChanged: (enabled) {
              _setSkipAuto(enabled);
              setSheetState(() {});
            },
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                key: const ValueKey('watch-intro-start'),
                onPressed: () {
                  _saveSkipPoints(
                    _skipPoints.copyWith(introStart: _currentSeconds),
                  );
                  setSheetState(() {});
                },
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 48),
                ),
                child: Text(l10n.watchSetIntroStart),
              ),
              OutlinedButton(
                key: const ValueKey('watch-intro-end'),
                onPressed: () {
                  _saveSkipPoints(
                    _skipPoints.copyWith(introEnd: _currentSeconds),
                  );
                  setSheetState(() {});
                },
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 48),
                ),
                child: Text(l10n.watchSetIntroEnd),
              ),
              OutlinedButton(
                key: const ValueKey('watch-outro-start'),
                onPressed: () {
                  _saveSkipPoints(
                    _skipPoints.copyWith(outroStart: _currentSeconds),
                  );
                  setSheetState(() {});
                },
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 48),
                ),
                child: Text(l10n.watchSetOutroStart),
              ),
              TextButton(
                key: const ValueKey('watch-clear-skip'),
                onPressed: _skipPoints.isEmpty
                    ? null
                    : () {
                        _saveSkipPoints(const WatchSkipPoints());
                        setSheetState(() {});
                      },
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                child: Text(l10n.watchClearSkipPoints),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            _skipPoints.isEmpty
                ? l10n.watchSkipNone
                : '${l10n.watchSetIntroStart}: '
                      '${_skipPoints.introStart == null ? '--:--' : formatClock(_skipPoints.introStart!)}'
                      ' · ${l10n.watchSetIntroEnd}: '
                      '${_skipPoints.introEnd == null ? '--:--' : formatClock(_skipPoints.introEnd!)}'
                      ' · ${l10n.watchSetOutroStart}: '
                      '${_skipPoints.outroStart == null ? '--:--' : formatClock(_skipPoints.outroStart!)}',
            key: const ValueKey('watch-skip-values'),
            style: TextStyle(
              color: theme.colorScheme.onSurfaceVariant,
              fontSize: 12,
              height: 1.4,
            ),
          ),
          _optionsLabel(context, l10n.watchGestures),
          Text(
            l10n.watchGestureHint,
            style: TextStyle(
              color: theme.colorScheme.onSurfaceVariant,
              fontSize: 11.5,
              height: 1.4,
            ),
          ),
          SwitchListTile(
            key: const ValueKey('watch-gesture-double-tap'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(l10n.watchGestureDoubleTap),
            value: _gestures.doubleTapSeek,
            onChanged: (enabled) {
              _setGestures(_gestures.copyWith(doubleTapSeek: enabled));
              setSheetState(() {});
            },
          ),
          SwitchListTile(
            key: const ValueKey('watch-gesture-swipe-seek'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(l10n.watchGestureSwipeSeek),
            value: _gestures.swipeSeek,
            onChanged: (enabled) {
              _setGestures(_gestures.copyWith(swipeSeek: enabled));
              setSheetState(() {});
            },
          ),
          SwitchListTile(
            key: const ValueKey('watch-gesture-swipe-brightness'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(l10n.watchGestureSwipeBrightness),
            value: _gestures.swipeBrightness,
            onChanged: (enabled) {
              _setGestures(_gestures.copyWith(swipeBrightness: enabled));
              setSheetState(() {});
            },
          ),
          const SizedBox(height: 4),
          Text(
            l10n.watchGestureSensitivity,
            style: TextStyle(
              color: theme.colorScheme.onSurfaceVariant,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final option in const [
                (0.5, 'precise'),
                (1.0, 'normal'),
                (2.0, 'fast'),
              ])
                ChoiceChip(
                  key: ValueKey('watch-sensitivity-${option.$2}'),
                  label: Text(switch (option.$2) {
                    'precise' => l10n.watchSensitivityPrecise,
                    'fast' => l10n.watchSensitivityFast,
                    _ => l10n.watchSensitivityNormal,
                  }),
                  selected: (_gestures.sensitivity - option.$1).abs() < 0.25,
                  onSelected: (_) {
                    _setGestures(_gestures.copyWith(sensitivity: option.$1));
                    setSheetState(() {});
                  },
                ),
            ],
          ),
          const SizedBox(height: 6),
          SwitchListTile(
            key: const ValueKey('watch-stats-overlay'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(l10n.watchStatsShow),
            value: _statsOverlay,
            onChanged: (enabled) {
              _setStatsOverlay(enabled);
              setSheetState(() {});
            },
          ),
        ],
      ),
    );
  }

  Widget _endCard(AppLocalizations l10n) {
    final next = _nextUnit;
    final recommended = _recommendedUnit();
    final countdown = _autoAdvance && next != null && _autoAdvanceTimer != null;
    final others = widget.data.units
        .where(
          (unit) =>
              unit.id != widget.data.unit.id && unit.id != recommended?.id,
        )
        .toList();
    final maxHeight = math.max(
      160.0,
      MediaQuery.sizeOf(context).height -
          (widget.data.units.length > 1 ? 290 : 200),
    );
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: 360, maxHeight: maxHeight),
      child: SingleChildScrollView(
        key: const ValueKey('watch-end-scroll'),
        child: DecoratedBox(
          key: const ValueKey('watch-end-card'),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(BestRadius.lg),
            border: Border.all(color: Colors.white12),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  l10n.episodeFinished,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (countdown) ...[
                  const SizedBox(height: 4),
                  Text(
                    l10n.watchAutoAdvanceCountdown(_autoAdvanceLeft),
                    key: const ValueKey('watch-auto-countdown'),
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                if (recommended != null) ...[
                  const SizedBox(height: 10),
                  _endRecommendation(recommended, l10n),
                ],
                const SizedBox(height: 10),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      key: const ValueKey('watch-end-replay'),
                      onPressed: _togglePlay,
                      icon: const Icon(Icons.replay, size: 18),
                      label: Text(l10n.replay),
                    ),
                    if (next != null)
                      OutlinedButton.icon(
                        key: const ValueKey('watch-next-episode'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white38),
                        ),
                        onPressed: () => _openEpisode(next),
                        icon: const Icon(Icons.skip_next_rounded, size: 18),
                        label: Text(l10n.seriesNextEpisode),
                      ),
                    TextButton.icon(
                      key: const ValueKey('watch-view-details'),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white70,
                      ),
                      onPressed: () =>
                          context.push(Routes.seriesOf(widget.data.media)),
                      icon: const Icon(Icons.info_outline, size: 18),
                      label: Text(l10n.watchViewDetails),
                    ),
                  ],
                ),
                if (others.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      l10n.watchMoreEpisodes,
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 40,
                    child: ListView.separated(
                      key: const ValueKey('watch-end-more-strip'),
                      scrollDirection: Axis.horizontal,
                      itemCount: others.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (context, index) {
                        final unit = others[index];
                        final title = unitTitle(l10n, unit);
                        return InkWell(
                          key: ValueKey('watch-end-episode-${unit.id}'),
                          borderRadius: BorderRadius.circular(BestRadius.sm),
                          onTap: () => _openEpisode(unit),
                          child: Container(
                            height: 40,
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(
                                BestRadius.sm,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 54,
                                  height: 32,
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(4),
                                    child: BestCover(
                                      title: widget.data.media.displayTitle,
                                      url: widget.data.media.coverUrl,
                                      radius: 0,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 96,
                                  ),
                                  child: Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textDirection: autoTextDirection(
                                      title,
                                      Directionality.of(context),
                                    ),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _endRecommendation(MediaUnit unit, AppLocalizations l10n) {
    final row = unit.id == widget.data.unit.id ? null : _unitProgress[unit.id];
    final title = unitTitle(l10n, unit);
    return Material(
      color: Colors.white.withValues(alpha: 0.06),
      borderRadius: BorderRadius.circular(BestRadius.sm),
      child: InkWell(
        key: const ValueKey('watch-recommended-card'),
        borderRadius: BorderRadius.circular(BestRadius.sm),
        onTap: () => _openEpisode(unit),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              SizedBox(
                width: 72,
                height: 44,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(BestRadius.xs + 1),
                  child: BestCover(
                    title: widget.data.media.displayTitle,
                    url: widget.data.media.coverUrl,
                    radius: 0,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      l10n.watchRecommended,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textDirection: autoTextDirection(
                        title,
                        Directionality.of(context),
                      ),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (row != null && (row.fraction > 0 || row.completed)) ...[
                      const SizedBox(height: 4),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(
                          value: row.completed ? 1 : row.fraction,
                          minHeight: 2.5,
                          backgroundColor: Colors.white24,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            row.completed ? Colors.white70 : BestColors.jade,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 4),
              const Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: Colors.white54,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _loading(AppLocalizations l10n) {
    final media = widget.data.media;
    return Stack(
      fit: StackFit.expand,
      children: [
        BestBackdrop(
          title: media.displayTitle,
          url: media.coverUrl,
          blur: 30,
          opacity: 0.34,
        ),
        ColoredBox(color: Colors.black.withValues(alpha: 0.58)),
        Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              32,
              MediaQuery.paddingOf(context).top + 72,
              32,
              48,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 46,
                  height: 46,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.8,
                    color: Colors.white70,
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  l10n.playbackPreparing,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  media.displayTitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  textDirection: autoTextDirection(
                    media.displayTitle,
                    Directionality.of(context),
                  ),
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  unitTitle(l10n, widget.data.unit),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                ),
                const SizedBox(height: 16),
                Text(
                  l10n.playbackPreparingBody,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white38,
                    fontSize: 11.5,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          top: MediaQuery.paddingOf(context).top + 4,
          left: 4,
          child: IconButton(
            tooltip: l10n.backToSeries,
            onPressed: _handleBack,
            icon: const Icon(Icons.arrow_back, color: Colors.white),
          ),
        ),
      ],
    );
  }

  Widget _errorView(AppLocalizations l10n) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.play_disabled_outlined,
              color: Colors.white54,
              size: 52,
            ),
            const SizedBox(height: 16),
            Text(
              l10n.playbackError,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              widget.data.media.displayTitle,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textDirection: autoTextDirection(
                widget.data.media.displayTitle,
                Directionality.of(context),
              ),
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 10),
            Text(
              _timedOut ? l10n.playbackTimeoutBody : l10n.playbackErrorHint,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white54,
                fontSize: 12,
                height: 1.5,
              ),
            ),
            if (_error != null && _error!.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white30, fontSize: 9.5),
              ),
            ],
            const SizedBox(height: 22),
            FilledButton.icon(
              onPressed: _open,
              icon: const Icon(Icons.refresh, size: 18),
              label: Text(l10n.retry),
            ),
            TextButton.icon(
              onPressed: () => context.push(Routes.sources),
              icon: const Icon(Icons.swap_horiz, size: 18),
              label: Text(l10n.sources),
            ),
            TextButton(onPressed: _handleBack, child: Text(l10n.backToSeries)),
          ],
        ),
      ),
    );
  }

  Widget _controls(
    BuildContext context,
    AppLocalizations l10n,
    VideoPlayerController controller,
    VideoPlayerValue value,
  ) {
    final padding = MediaQuery.paddingOf(context);
    final duration = value.duration;
    final totalMs = duration.inMilliseconds;
    final positionMs = _dragSeconds != null
        ? (_dragSeconds! * 1000).round()
        : value.position.inMilliseconds;
    final shownPosition = Duration(
      milliseconds: positionMs.clamp(0, math.max(totalMs, 0)),
    );
    final step = _seekStep;
    final upNext = _nextUpUnits();

    return Stack(
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.black87, Colors.transparent],
              ),
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(4, padding.top + 4, 12, 32),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  IconButton(
                    tooltip: l10n.backToSeries,
                    onPressed: _handleBack,
                    icon: const Icon(Icons.arrow_back, color: Colors.white),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Tooltip(
                        message: l10n.episodes,
                        child: InkWell(
                          key: const ValueKey('watch-episode-picker'),
                          onTap: widget.data.units.isEmpty
                              ? null
                              : _showEpisodes,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.data.media.displayTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textDirection: autoTextDirection(
                                  widget.data.media.displayTitle,
                                  Directionality.of(context),
                                ),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      unitTitle(l10n, widget.data.unit),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textDirection: autoTextDirection(
                                        unitTitle(l10n, widget.data.unit),
                                        Directionality.of(context),
                                      ),
                                      style: const TextStyle(
                                        color: Colors.white60,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                  if (widget.data.units.isNotEmpty)
                                    const Icon(
                                      Icons.keyboard_arrow_down_rounded,
                                      size: 18,
                                      color: Colors.white60,
                                    ),
                                ],
                              ),
                              if (widget.data.sample) ...[
                                const SizedBox(height: 4),
                                Text(
                                  l10n.sampleStream,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white38,
                                    fontSize: 10,
                                    letterSpacing: 0,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('watch-markers-button'),
                    tooltip: l10n.watchMarkers,
                    onPressed: _showMarkers,
                    icon: const Icon(
                      Icons.bookmarks_outlined,
                      color: Colors.white,
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('watch-bookmark-button'),
                    tooltip: l10n.watchAddBookmark,
                    onPressed: () => unawaited(_promptAddBookmark()),
                    icon: const Icon(
                      Icons.bookmark_add_outlined,
                      color: Colors.white,
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('watch-options-button'),
                    tooltip: l10n.watchOptions,
                    onPressed: _showOptions,
                    icon: const Icon(Icons.tune, color: Colors.white),
                  ),
                  IconButton(
                    key: const ValueKey('watch-lock-button'),
                    tooltip: l10n.watchLockControls,
                    onPressed: _lockControls,
                    icon: const Icon(Icons.lock_outline, color: Colors.white),
                  ),
                ],
              ),
            ),
          ),
        ),
        Center(
          child: value.isCompleted
              ? Padding(
                  padding: EdgeInsets.only(
                    bottom: widget.data.units.length > 1 ? 190 : 110,
                  ),
                  child: _endCard(l10n),
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _RoundButton(
                      icon: step == 10
                          ? Icons.replay_10
                          : Icons.fast_rewind_rounded,
                      tooltip: l10n.skipBackSeconds(step),
                      onPressed: () =>
                          _seekBy(-step, feedback: l10n.skipBackSeconds(step)),
                    ),
                    const SizedBox(width: 26),
                    _RoundButton(
                      icon: value.isPlaying ? Icons.pause : Icons.play_arrow,
                      tooltip: value.isPlaying ? l10n.pause : l10n.play,
                      big: true,
                      onPressed: _togglePlay,
                    ),
                    const SizedBox(width: 26),
                    _RoundButton(
                      icon: step == 10
                          ? Icons.forward_10
                          : Icons.fast_forward_rounded,
                      tooltip: l10n.skipForwardSeconds(step),
                      onPressed: () => _seekBy(
                        step,
                        feedback: l10n.skipForwardSeconds(step),
                      ),
                    ),
                  ],
                ),
        ),
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [Colors.black87, Colors.transparent],
              ),
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 44, 16, padding.bottom + 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (upNext.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: WatchNextUpStrip(
                        units: upNext,
                        currentUnitId: widget.data.unit.id,
                        progress: _unitProgress,
                        currentFraction: totalMs > 0
                            ? (positionMs / totalMs).clamp(0.0, 1.0)
                            : 0,
                        coverUrl: widget.data.media.coverUrl,
                        workTitle: widget.data.media.displayTitle,
                        onSelected: _openEpisode,
                      ),
                    ),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: LayoutBuilder(
                      builder: (context, sliderConstraints) {
                        final slider = SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 3,
                            activeTrackColor: BestColors.jade,
                            inactiveTrackColor: Colors.white24,
                            thumbColor: BestColors.jade,
                            overlayColor: BestColors.jade.withValues(
                              alpha: 0.18,
                            ),
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 6,
                            ),
                            overlayShape: const RoundSliderOverlayShape(
                              overlayRadius: 16,
                            ),
                          ),
                          child: Slider(
                            value: totalMs <= 0
                                ? 0
                                : positionMs.clamp(0, totalMs).toDouble(),
                            max: totalMs <= 0 ? 1 : totalMs.toDouble(),
                            onChangeStart: (value) {
                              _hideTimer?.cancel();
                              setState(() => _dragSeconds = value / 1000);
                            },
                            onChanged: (value) {
                              setState(() => _dragSeconds = value / 1000);
                            },
                            onChangeEnd: (value) async {
                              await controller.seekTo(
                                Duration(milliseconds: value.round()),
                              );
                              if (mounted) setState(() => _dragSeconds = null);
                              _showControls();
                            },
                          ),
                        );
                        if (_markers.isEmpty || totalMs <= 0) return slider;
                        final usable = math.max(
                          0.0,
                          sliderConstraints.maxWidth - 32,
                        );
                        return Stack(
                          alignment: Alignment.center,
                          children: [
                            slider,
                            Positioned.fill(
                              child: IgnorePointer(
                                child: Stack(
                                  children: [
                                    for (var i = 0; i < _markers.length; i++)
                                      if (_markers[i].seconds * 1000 <=
                                              totalMs &&
                                          _markers[i].seconds >= 0)
                                        Positioned(
                                          left:
                                              16 +
                                              usable *
                                                  (_markers[i].seconds *
                                                      1000 /
                                                      totalMs) -
                                              3,
                                          top: 12,
                                          child: Container(
                                            key: ValueKey(
                                              'watch-slider-marker-$i',
                                            ),
                                            width: 6,
                                            height: 6,
                                            decoration: const BoxDecoration(
                                              color: BestColors.amber,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                        ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  Row(
                    children: [
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: Text(
                          '${formatClock(shownPosition.inSeconds)} / '
                          '${formatClock(duration.inSeconds)}',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      const Spacer(),
                      if (_cues.isNotEmpty)
                        IconButton(
                          tooltip: _subtitlesOn
                              ? l10n.subtitlesOn
                              : l10n.subtitlesOff,
                          onPressed: _toggleSubtitles,
                          icon: Icon(
                            _subtitlesOn
                                ? Icons.closed_caption
                                : Icons.closed_caption_off_outlined,
                            color: _subtitlesOn
                                ? BestColors.jade
                                : Colors.white70,
                          ),
                        ),
                      PopupMenuButton<double>(
                        tooltip: l10n.playbackSpeed,
                        initialValue: _speed,
                        onSelected: _setSpeed,
                        itemBuilder: (context) => [
                          for (final speed in _speeds)
                            PopupMenuItem<double>(
                              value: speed,
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 24,
                                    child: speed == _speed
                                        ? const Icon(Icons.check, size: 16)
                                        : null,
                                  ),
                                  Text(_speedLabel(speed)),
                                ],
                              ),
                            ),
                        ],
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 8,
                          ),
                          child: Text(
                            _speedLabel(_speed),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        key: const ValueKey('watch-minimize-button'),
                        tooltip: l10n.watchMinimize,
                        onPressed: () => unawaited(_minimizePlayer()),
                        icon: const Icon(
                          Icons.picture_in_picture_alt,
                          color: Colors.white,
                        ),
                      ),
                      IconButton(
                        tooltip: _fullscreen
                            ? l10n.exitFullscreen
                            : l10n.fullscreen,
                        onPressed: _toggleFullscreen,
                        icon: Icon(
                          _fullscreen
                              ? Icons.fullscreen_exit
                              : Icons.fullscreen,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Captions sit above the picture, not inside the control layer, so pausing to
/// read a line does not also hide it. Two outlines keep white text readable on
/// a bright frame without a background box.
class _SubtitleOverlay extends StatelessWidget {
  const _SubtitleOverlay({required this.text, required this.bottom});

  final String text;
  final double bottom;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 18,
      right: 18,
      bottom: bottom,
      child: IgnorePointer(
        child: AnimatedPadding(
          duration: const Duration(milliseconds: 180),
          padding: EdgeInsets.only(
            bottom: MediaQuery.paddingOf(context).bottom,
          ),
          child: Center(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.62),
                borderRadius: BorderRadius.circular(BestRadius.sm),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                child: Text(
                  text,
                  textAlign: TextAlign.center,
                  textDirection: autoTextDirection(
                    text,
                    Directionality.of(context),
                  ),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: BestFontFamily.heading,
                    color: Colors.white,
                    fontSize: 16.5,
                    height: 1.38,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0,
                    shadows: [
                      Shadow(blurRadius: 6, color: Colors.black),
                      Shadow(
                        blurRadius: 2,
                        offset: Offset(1, 1),
                        color: Colors.black,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.big = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final size = big ? 68.0 : 46.0;
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      iconSize: big ? 38 : 24,
      style: IconButton.styleFrom(
        backgroundColor: big
            ? BestColors.jade
            : Colors.black.withValues(alpha: 0.35),
        foregroundColor: big ? BestColors.ink : Colors.white,
        fixedSize: Size(size, size),
      ),
      icon: Icon(icon),
    );
  }
}

void _leave(BuildContext context) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go(Routes.home);
  }
}
