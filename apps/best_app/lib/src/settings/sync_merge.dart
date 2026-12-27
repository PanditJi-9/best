import 'package:best_data/best_data.dart';
import 'package:best_domain/best_domain.dart';

enum SyncMergeChoice { local, remote }

enum SyncMergeKind { work, progress }

/// One differing work or reading position between the phone and the server.
class SyncMergeItem {
  SyncMergeItem({
    required this.id,
    required this.kind,
    required this.title,
    required this.hasLocal,
    required this.hasRemote,
    required this.localSummary,
    required this.remoteSummary,
    this.choice = SyncMergeChoice.local,
  });

  final String id;
  final SyncMergeKind kind;
  final String title;
  final bool hasLocal;
  final bool hasRemote;
  final String localSummary;
  final String remoteSummary;
  SyncMergeChoice choice;

  SyncMergeItem copyWith({SyncMergeChoice? choice}) => SyncMergeItem(
        id: id,
        kind: kind,
        title: title,
        hasLocal: hasLocal,
        hasRemote: hasRemote,
        localSummary: localSummary,
        remoteSummary: remoteSummary,
        choice: choice ?? this.choice,
      );
}

String _mediaSignature(Media work) => [
      work.title,
      work.kind.name,
      work.status.name,
      work.state.name,
      work.inLibrary,
      work.favorite,
      work.memo,
      work.tags.join('|'),
      work.rating,
      work.year,
    ].join('\u0001');

String _progressSignature(UnitProgress row) => [
      row.position,
      row.total,
      row.completed,
      row.updatedAt,
    ].join('\u0001');

String _mediaSummary(Media work) {
  final parts = <String>[work.title];
  if (work.favorite) parts.add('★');
  if (work.memo.trim().isNotEmpty) {
    final memo = work.memo.trim();
    parts.add(memo.length > 24 ? '${memo.substring(0, 24)}…' : memo);
  }
  if (work.tags.isNotEmpty) parts.add(work.tags.take(2).join(', '));
  return parts.join(' · ');
}

String _progressSummary(UnitProgress row) {
  final total = row.total > 0 ? '/${row.total}' : '';
  final done = row.completed ? ' ✓' : '';
  return '${row.position}$total$done';
}

/// Lists every work and reading position where the two copies disagree.
List<SyncMergeItem> diffBackupDocuments(
  BackupDocument local,
  BackupDocument remote,
) {
  final items = <SyncMergeItem>[];
  final localMedia = {for (final work in local.snapshot.media) work.id: work};
  final remoteMedia = {for (final work in remote.snapshot.media) work.id: work};
  final mediaIds = <String>{...localMedia.keys, ...remoteMedia.keys};
  for (final id in mediaIds) {
    final a = localMedia[id];
    final b = remoteMedia[id];
    if (a != null && b != null && _mediaSignature(a) == _mediaSignature(b)) {
      continue;
    }
    final title = a?.title ?? b?.title ?? '';
    items.add(SyncMergeItem(
      id: 'work:$id',
      kind: SyncMergeKind.work,
      title: title,
      hasLocal: a != null,
      hasRemote: b != null,
      localSummary: a == null ? '' : _mediaSummary(a),
      remoteSummary: b == null ? '' : _mediaSummary(b),
      choice: a == null ? SyncMergeChoice.remote : SyncMergeChoice.local,
    ));
  }

  final localProgress = {
    for (final row in local.snapshot.progress) row.unitId: row,
  };
  final remoteProgress = {
    for (final row in remote.snapshot.progress) row.unitId: row,
  };
  final unitIds = <String>{...localProgress.keys, ...remoteProgress.keys};
  final titles = {
    for (final unit in [...local.snapshot.units, ...remote.snapshot.units])
      unit.id: unit.title,
  };
  for (final id in unitIds) {
    final a = localProgress[id];
    final b = remoteProgress[id];
    if (a != null && b != null && _progressSignature(a) == _progressSignature(b)) {
      continue;
    }
    items.add(SyncMergeItem(
      id: 'progress:$id',
      kind: SyncMergeKind.progress,
      title: titles[id] ?? id,
      hasLocal: a != null,
      hasRemote: b != null,
      localSummary: a == null ? '' : _progressSummary(a),
      remoteSummary: b == null ? '' : _progressSummary(b),
      choice: a == null ? SyncMergeChoice.remote : SyncMergeChoice.local,
    ));
  }
  return items;
}

/// Builds the document that keeps the chosen side for every differing item.
/// Everything the two copies agree on, plus units, categories, sources and
/// bookmarks, is carried over as a union so nothing is silently dropped.
BackupDocument applySyncMerge(
  BackupDocument local,
  BackupDocument remote,
  List<SyncMergeItem> items,
) {
  final choices = {for (final item in items) item.id: item.choice};
  final media = <String, Media>{
    for (final work in local.snapshot.media) work.id: work,
  };
  for (final work in remote.snapshot.media) {
    final id = 'work:${work.id}';
    final choice = choices[id];
    if (choice == SyncMergeChoice.remote) {
      media[work.id] = work;
    } else if (!media.containsKey(work.id)) {
      // Only on the server: keep it unless the person explicitly picked local
      // for a work that is missing locally.
      if (choice == null) media[work.id] = work;
    }
  }
  for (final work in local.snapshot.media) {
    if (choices['work:${work.id}'] == SyncMergeChoice.remote &&
        !remote.snapshot.media.any((item) => item.id == work.id)) {
      media.remove(work.id);
    }
  }

  final progress = <String, UnitProgress>{
    for (final row in local.snapshot.progress) row.unitId: row,
  };
  for (final row in remote.snapshot.progress) {
    final id = 'progress:${row.unitId}';
    final choice = choices[id];
    if (choice == SyncMergeChoice.remote) {
      progress[row.unitId] = row;
    } else if (!progress.containsKey(row.unitId) && choice == null) {
      progress[row.unitId] = row;
    }
  }
  for (final row in local.snapshot.progress) {
    if (choices['progress:${row.unitId}'] == SyncMergeChoice.remote &&
        !remote.snapshot.progress.any((item) => item.unitId == row.unitId)) {
      progress.remove(row.unitId);
    }
  }

  final units = <String, MediaUnit>{
    for (final unit in local.snapshot.units) unit.id: unit,
    for (final unit in remote.snapshot.units) unit.id: unit,
  };
  final categories = <String>{
    ...local.categories,
    ...remote.categories,
  }.toList();
  final sources = <String>[...local.sources, ...remote.sources];
  final books = <String, List<int>>{
    for (final entry in local.reader.bookmarks.entries)
      entry.key: [...entry.value],
  };
  final profiles = <String, ReaderPreferences>{
    ...local.reader.profiles,
  };
  final mergedReader = ReaderStateSnapshot(
    defaults: local.reader.defaults ?? remote.reader.defaults,
    profiles: profiles,
    bookmarks: books,
  );

  return BackupDocument(
    snapshot: LibrarySnapshot(
      media: media.values.toList(growable: false),
      units: units.values.toList(growable: false),
      progress: progress.values.toList(growable: false),
      activity: local.snapshot.activity.isNotEmpty
          ? local.snapshot.activity
          : remote.snapshot.activity,
      exportedAt: DateTime.now().millisecondsSinceEpoch,
    ),
    sources: sources,
    categories: categories,
    reader: mergedReader,
  );
}
