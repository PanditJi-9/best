import 'package:best_app/features/downloads/controllers/queue_controller.dart';
import 'package:best_app/features/downloads/models/queue_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Queue controller supports pause, resume, prioritize, and cancel', () {
    final QueueController ctrl = QueueController();
    ctrl.enqueue(
      const UnifiedQueueItem(
        id: 'j1',
        seriesTitle: 'Series A',
        chapterTitle: 'Ch 1',
        kind: QueueJobKind.download,
        status: QueueJobStatus.queued,
        completedUnits: 2,
        totalUnits: 10,
      ),
    );
    ctrl.enqueue(
      const UnifiedQueueItem(
        id: 'j2',
        seriesTitle: 'Series B',
        chapterTitle: 'Ch 5',
        kind: QueueJobKind.translation,
        status: QueueJobStatus.queued,
        completedUnits: 0,
        totalUnits: 15,
      ),
    );

    ctrl.prioritizeNext('j2');
    expect(ctrl.state.first.id, 'j2');

    ctrl.pause('j2', reason: 'SevereThermal');
    expect(ctrl.state.first.status, QueueJobStatus.paused);
    expect(ctrl.state.first.pauseReason, 'SevereThermal');

    ctrl.resume('j2');
    expect(ctrl.state.first.status, QueueJobStatus.queued);

    ctrl.cancel('j1');
    expect(ctrl.state.length, 1);
  });
}
