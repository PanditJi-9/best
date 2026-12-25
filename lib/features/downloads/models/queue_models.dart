import 'package:flutter/foundation.dart';

enum QueueJobKind { download, translation, nightRead }

enum QueueJobStatus { queued, running, paused, completed, failed, cancelled }

@immutable
class UnifiedQueueItem {
  const UnifiedQueueItem({
    required this.id,
    required this.seriesTitle,
    required this.chapterTitle,
    required this.kind,
    required this.status,
    required this.completedUnits,
    required this.totalUnits,
    this.pauseReason,
  });

  final String id;
  final String seriesTitle;
  final String chapterTitle;
  final QueueJobKind kind;
  final QueueJobStatus status;
  final int completedUnits;
  final int totalUnits;
  final String? pauseReason;

  double get progress =>
      totalUnits <= 0 ? 0.0 : (completedUnits / totalUnits).clamp(0.0, 1.0);

  UnifiedQueueItem copyWith({
    QueueJobStatus? status,
    int? completedUnits,
    String? pauseReason,
  }) {
    return UnifiedQueueItem(
      id: id,
      seriesTitle: seriesTitle,
      chapterTitle: chapterTitle,
      kind: kind,
      status: status ?? this.status,
      completedUnits: completedUnits ?? this.completedUnits,
      totalUnits: totalUnits,
      pauseReason: pauseReason,
    );
  }
}
