import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:video_player/video_player.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../l10n/generated/app_localizations.dart';
import '../labels.dart';
import '../navigation.dart';
import '../providers.dart';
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

    return Theme(
      data: bestTheme(Brightness.dark),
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
                  size: 18),
              label: Text(error is SourceNotInstalled
                  ? l10n.directoryTitle
                  : l10n.retry),
            ),
          ),
        ),
        data: (data) => _WatchView(
            key: ValueKey(data.unit.id), data: data, fromStart: fromStart),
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
          Positioned(
            top: MediaQuery.paddingOf(context).top + 4,
            left: 4,
            child: IconButton(
              tooltip: AppLocalizations.of(context).backToSeries,
              onPressed: () => _leave(context),
              icon: const Icon(Icons.arrow_back, color: Colors.white),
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
  bool _autoAdvance = false;
  bool _rotationLocked = false;
  int _seekStep = 10;
  _VideoFit _fitMode = _VideoFit.contain;
  int? _sleepMinutes;
  Duration? _sleepRemaining;
  Timer? _sleepTimer;
  Timer? _autoAdvanceTimer;
  int _autoAdvanceLeft = 0;
  int _lastSavedSecond = -1;

  /// Whole seconds of playback not yet written to the activity log. A save
  /// lands every five seconds, so this is a coarse clock, not a stopwatch.
  int _watchedSeconds = 0;

  /// Captions for this stream. Empty when the source ships none, or when the
  /// file could not be read: a broken subtitle must never stop a film.
  List<SubtitleCue> _cues = const [];
  bool _subtitlesOn = true;
  String? _subtitleText;

  static const List<double> _speeds = [
    0.5,
    0.75,
    1.0,
    1.25,
    1.5,
    1.75,
    2.0,
  ];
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
    unawaited(_open());
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _feedbackTimer?.cancel();
    _sleepTimer?.cancel();
    _autoAdvanceTimer?.cancel();
    _saveFinal();
    final controller = _controller;
    controller?.removeListener(_onValue);
    unawaited(controller?.dispose() ?? Future<void>.value());
    unawaited(_keepAwake(false));
    if (_fullscreen) {
      unawaited(SystemChrome.setPreferredOrientations(const []));
      unawaited(
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge),
      );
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
    unawaited(_keepAwake(value.isPlaying));
    if (value.isCompleted) {
      // Bring back replay and next-episode actions when the episode ends.
      if (!value.isPlaying) _maybeStartAutoAdvance();
      if (!_controlsVisible) _showControls();
    } else {
      _cancelAutoAdvance();
    }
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
        unawaited(
          _repository.recordActivity(minutes: minutes),
        );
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
        _episodeSheetOpen ||
        _optionsSheetOpen ||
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
    if (_locked) return;
    if (!_controlsVisible) setState(() => _controlsVisible = true);
    _scheduleHide();
  }

  void _toggleControls() {
    if (_locked) return;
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
      setState(() => _seekFeedback = null);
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
    if (_fullscreen) {
      await _toggleFullscreen();
      return;
    }
    _leave(context);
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
          borderRadius:
              BorderRadius.vertical(top: Radius.circular(BestRadius.sheet)),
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
          } catch (_) {/* The player reports its error. */}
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
      Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
        builder: (_) => WatchScreen(
          sourceId: widget.data.media.ref.sourceId,
          url: widget.data.media.ref.url,
          unitUrl: unit.url,
        ),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final controller = _controller;

    return PopScope(
      canPop: !_fullscreen,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _fullscreen) unawaited(_toggleFullscreen());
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

                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      _videoSurface(controller, value),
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
                          onDoubleTapDown: (details) =>
                              _doubleTapPosition = details.localPosition,
                          onDoubleTap: () {
                            final position = _doubleTapPosition;
                            _doubleTapPosition = null;
                            if (position == null) return;
                            final backward =
                                position.dx < constraints.maxWidth / 2;
                            final step = _seekStep;
                            unawaited(_seekBy(
                              backward ? -step : step,
                              feedback: backward
                                  ? l10n.skipBackSeconds(step)
                                  : l10n.skipForwardSeconds(step),
                            ));
                          },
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
                          child:
                              _controls(context, l10n, controller, value),
                        ),
                      ),
                      if (_seekFeedback case final feedback?)
                        IgnorePointer(
                          child: Align(
                            alignment: feedback.forward
                                ? Alignment.centerRight
                                : Alignment.centerLeft,
                            child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 28),
                              child: DecoratedBox(
                                key: const ValueKey('watch-seek-feedback'),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.62),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 16, vertical: 10),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(feedback.icon,
                                          color: Colors.white, size: 26),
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
                          bottom: _controlsVisible ? 96 : 26,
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
                                    horizontal: 10, vertical: 6),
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
                                    backgroundColor:
                                        const Color(0xB8000000),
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
          borderRadius:
              BorderRadius.vertical(top: Radius.circular(BestRadius.sheet)),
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
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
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
                  key: ValueKey('watch-fit-${mode.name}'),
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
        ],
      ),
    );
  }

  Widget _endCard(AppLocalizations l10n) {
    final next = _nextUnit;
    final countdown = _autoAdvance && next != null && _autoAdvanceTimer != null;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 360),
      child: DecoratedBox(
        key: const ValueKey('watch-end-card'),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(BestRadius.lg),
          border: Border.all(color: Colors.white12),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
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
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 10,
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
                ],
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
                  style: const TextStyle(
                    color: Colors.white54,
                    fontSize: 12,
                  ),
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
                style: const TextStyle(
                  color: Colors.white30,
                  fontSize: 9.5,
                ),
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
            TextButton(
              onPressed: _handleBack,
              child: Text(l10n.backToSeries),
            ),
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
                          onTap:
                              widget.data.units.isEmpty ? null : _showEpisodes,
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
                              Row(children: [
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
                                      color: Colors.white60, fontSize: 12),
                                )),
                                if (widget.data.units.isNotEmpty)
                                  const Icon(Icons.keyboard_arrow_down_rounded,
                                      size: 18, color: Colors.white60),
                              ]),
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
              ? _endCard(l10n)
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _RoundButton(
                      icon: step == 10
                          ? Icons.replay_10
                          : Icons.fast_rewind_rounded,
                      tooltip: l10n.skipBackSeconds(step),
                      onPressed: () => _seekBy(-step,
                          feedback: l10n.skipBackSeconds(step)),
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
                      onPressed: () => _seekBy(step,
                          feedback: l10n.skipForwardSeconds(step)),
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
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 3,
                        activeTrackColor: BestColors.jade,
                        inactiveTrackColor: Colors.white24,
                        thumbColor: BestColors.jade,
                        overlayColor: BestColors.jade.withValues(alpha: 0.18),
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
                            color:
                                _subtitlesOn ? BestColors.jade : Colors.white70,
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
                        tooltip:
                            _fullscreen ? l10n.exitFullscreen : l10n.fullscreen,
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
            child: Text(
              text,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                height: 1.32,
                fontWeight: FontWeight.w600,
                shadows: [
                  Shadow(blurRadius: 6, color: Colors.black87),
                  Shadow(
                      blurRadius: 2, offset: Offset(1, 1), color: Colors.black),
                ],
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
    super.key,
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
        backgroundColor:
            big ? BestColors.jade : Colors.black.withValues(alpha: 0.35),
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
