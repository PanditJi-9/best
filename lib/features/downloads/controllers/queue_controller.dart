import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/queue_models.dart';

class QueueController extends StateNotifier<List<UnifiedQueueItem>> {
  QueueController() : super(const <UnifiedQueueItem>[]);

  void enqueue(UnifiedQueueItem item) {
    state = <UnifiedQueueItem>[...state, item];
  }

  void pause(String id, {String? reason}) {
    state = <UnifiedQueueItem>[
      for (final UnifiedQueueItem item in state)
        if (item.id == id)
          item.copyWith(status: QueueJobStatus.paused, pauseReason: reason)
        else
          item,
    ];
  }

  void resume(String id) {
    state = <UnifiedQueueItem>[
      for (final UnifiedQueueItem item in state)
        if (item.id == id)
          item.copyWith(status: QueueJobStatus.queued)
        else
          item,
    ];
  }

  void prioritizeNext(String id) {
    final int idx = state.indexWhere((UnifiedQueueItem item) => item.id == id);
    if (idx <= 0) return;
    final UnifiedQueueItem target = state[idx];
    final List<UnifiedQueueItem> rest = <UnifiedQueueItem>[
      for (int i = 0; i < state.length; i++)
        if (i != idx) state[i],
    ];
    state = <UnifiedQueueItem>[target, ...rest];
  }

  void updateProgress(String id, int completed) {
    state = state
        .map(
          (UnifiedQueueItem item) =>
              item.id == id ? item.copyWith(completedUnits: completed) : item,
        )
        .toList(growable: false);
  }

  void complete(String id) {
    state = state
        .map(
          (UnifiedQueueItem item) => item.id == id
              ? item.copyWith(
                  status: QueueJobStatus.completed,
                  completedUnits: item.totalUnits,
                )
              : item,
        )
        .toList(growable: false);
  }

  void cancel(String id) {
    state = <UnifiedQueueItem>[
      for (final UnifiedQueueItem item in state)
        if (item.id != id) item,
    ];
  }
}

final StateNotifierProvider<QueueController, List<UnifiedQueueItem>>
unifiedQueueProvider =
    StateNotifierProvider<QueueController, List<UnifiedQueueItem>>(
      (Ref ref) => QueueController(),
    );

final StateProvider<bool> wifiOnlyDownloadsProvider = StateProvider<bool>(
  (Ref ref) => true,
);
