import '../content/level_catalog.dart';

enum LevelProgressStatus { locked, available, inProgress, completed }

class LevelProgress {
  final Map<String, LevelProgressStatus> levels;
  final Set<String> processedSessionIds;
  const LevelProgress({
    required this.levels,
    required this.processedSessionIds,
  });

  LevelProgressStatus statusOf(String id) =>
      levels[id] ?? LevelProgressStatus.locked;
}

/// Pure transition rules. Catalog order defines the pathway, independently of content.
class LevelProgressionPolicy {
  const LevelProgressionPolicy();

  LevelProgress initial() => LevelProgress(
    levels: {
      for (final level in LevelCatalog.all)
        level.id: level.number == 1
            ? LevelProgressStatus.available
            : LevelProgressStatus.locked,
    },
    processedSessionIds: const {},
  );

  LevelProgress start(LevelProgress progress, String levelId) {
    _validate(levelId);
    final status = progress.statusOf(levelId);
    if (status == LevelProgressStatus.locked) {
      throw StateError('Level is locked: $levelId');
    }
    if (status != LevelProgressStatus.available) return progress;
    return LevelProgress(
      levels: {...progress.levels, levelId: LevelProgressStatus.inProgress},
      processedSessionIds: progress.processedSessionIds,
    );
  }

  LevelProgress finish(
    LevelProgress progress, {
    required String levelId,
    required String sessionId,
    required bool levelComplete,
  }) {
    _validate(levelId);
    if (sessionId.isEmpty) throw ArgumentError('Session ID must not be empty');
    if (progress.processedSessionIds.contains(sessionId)) return progress;
    if (progress.statusOf(levelId) == LevelProgressStatus.locked) {
      throw StateError('Level is locked: $levelId');
    }
    final levels = Map<String, LevelProgressStatus>.of(progress.levels);
    if (levelComplete) {
      final alreadyComplete = levels[levelId] == LevelProgressStatus.completed;
      levels[levelId] = LevelProgressStatus.completed;
      final index = LevelCatalog.all.indexWhere((level) => level.id == levelId);
      if (!alreadyComplete && index + 1 < LevelCatalog.all.length) {
        final next = LevelCatalog.all[index + 1].id;
        if (levels[next] == LevelProgressStatus.locked) {
          levels[next] = LevelProgressStatus.available;
        }
      }
    } else if (levels[levelId] != LevelProgressStatus.completed) {
      levels[levelId] = LevelProgressStatus.available;
    }
    return LevelProgress(
      levels: levels,
      processedSessionIds: {...progress.processedSessionIds, sessionId},
    );
  }

  void _validate(String id) {
    if (LevelCatalog.byId(id) == null) {
      throw ArgumentError.value(id, 'levelId', 'Unknown level');
    }
  }
}
