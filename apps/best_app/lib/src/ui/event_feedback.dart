import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';

/// The moments a reader can tailor feedback for.
enum FeedbackEvent { pageTurn, save, downloadComplete }

/// How strong a haptic pulse is for an event.
enum FeedbackLevel { off, subtle, strong }

class FeedbackEventPrefs {
  const FeedbackEventPrefs({required this.sound, required this.haptics});

  final bool sound;
  final FeedbackLevel haptics;

  FeedbackEventPrefs copyWith({bool? sound, FeedbackLevel? haptics}) =>
      FeedbackEventPrefs(
        sound: sound ?? this.sound,
        haptics: haptics ?? this.haptics,
      );
}

class EventFeedbackSettings {
  const EventFeedbackSettings({required this.events});

  final Map<FeedbackEvent, FeedbackEventPrefs> events;

  FeedbackEventPrefs forEvent(FeedbackEvent event) =>
      events[event] ??
      const FeedbackEventPrefs(sound: false, haptics: FeedbackLevel.subtle);
}

String _soundKey(FeedbackEvent event) => 'feedback_${event.name}_sound';
String _hapticsKey(FeedbackEvent event) => 'feedback_${event.name}_haptics';

FeedbackLevel _parseLevel(String? raw) {
  for (final level in FeedbackLevel.values) {
    if (level.name == raw) return level;
  }
  return FeedbackLevel.subtle;
}

class EventFeedbackController extends Notifier<EventFeedbackSettings> {
  @override
  EventFeedbackSettings build() {
    final prefs = ref.watch(preferencesProvider);
    return EventFeedbackSettings(
      events: Map<FeedbackEvent, FeedbackEventPrefs>.unmodifiable({
        for (final event in FeedbackEvent.values)
          event: FeedbackEventPrefs(
            sound: prefs?.getBool(_soundKey(event)) ?? false,
            haptics: _parseLevel(prefs?.getString(_hapticsKey(event))),
          ),
      }),
    );
  }

  void setSound(FeedbackEvent event, bool value) {
    final current = state.forEvent(event);
    if (current.sound == value) return;
    state = EventFeedbackSettings(
      events: Map<FeedbackEvent, FeedbackEventPrefs>.unmodifiable({
        ...state.events,
        event: current.copyWith(sound: value),
      }),
    );
    unawaited(ref.read(preferencesProvider)?.setBool(_soundKey(event), value));
  }

  void setHaptics(FeedbackEvent event, FeedbackLevel value) {
    final current = state.forEvent(event);
    if (current.haptics == value) return;
    state = EventFeedbackSettings(
      events: Map<FeedbackEvent, FeedbackEventPrefs>.unmodifiable({
        ...state.events,
        event: current.copyWith(haptics: value),
      }),
    );
    unawaited(
      ref.read(preferencesProvider)?.setString(_hapticsKey(event), value.name),
    );
  }
}

final NotifierProvider<EventFeedbackController, EventFeedbackSettings>
eventFeedbackProvider =
    NotifierProvider<EventFeedbackController, EventFeedbackSettings>(
      EventFeedbackController.new,
    );

abstract final class EventFeedback {
  /// Plays the configured sound and haptic for [event]. Platform errors are
  /// swallowed: feedback is a nicety, never a reason a tap fails.
  static void emit(WidgetRef ref, FeedbackEvent event) {
    final prefs = ref.read(eventFeedbackProvider).forEvent(event);
    if (prefs.sound) {
      unawaited(
        SystemSound.play(SystemSoundType.click).catchError((Object _) {}),
      );
    }
    switch (prefs.haptics) {
      case FeedbackLevel.off:
        break;
      case FeedbackLevel.subtle:
        unawaited(HapticFeedback.selectionClick().catchError((Object _) {}));
        break;
      case FeedbackLevel.strong:
        unawaited(HapticFeedback.mediumImpact().catchError((Object _) {}));
        break;
    }
  }
}
