import 'package:flutter/foundation.dart';
import '../content/level_catalog.dart';
import '../domain/adaptive_assessment.dart';
import '../domain/level_progression.dart';
import '../persistence/adaptive_progress_repository.dart';
import '../persistence/level_progress_repository.dart';
import '../persistence/session_result_persistence.dart';

class LevelProgressionService extends ChangeNotifier {
  final String childId;
  final LevelProgressRepository repository;
  final LevelProgressionPolicy policy;
  final bool allowUnscopedRecovery;
  LevelProgress progress;
  bool loaded = false;
  String? error;
  Future<void> _queue = Future.value();

  LevelProgressionService({
    required this.childId,
    required this.repository,
    this.policy = const LevelProgressionPolicy(),
    this.allowUnscopedRecovery = false,
  }) : progress = policy.initial() {
    if (childId.isEmpty) throw ArgumentError('Child ID must not be empty');
  }

  void reportError(String? message) {
    error = message;
    notifyListeners();
  }

  Future<void> _serial(Future<void> Function() operation) {
    final next = _queue.then((_) => operation());
    _queue = next.catchError((Object _) {});
    return next;
  }

  Future<void> load() => _serial(() async {
    progress = await repository.load(childId) ?? policy.initial();
    loaded = true;
    error = null;
    notifyListeners();
  });

  bool canLaunch(String id) =>
      loaded &&
      LevelCatalog.byId(id)?.isImplemented == true &&
      progress.statusOf(id) != LevelProgressStatus.locked;

  Future<void> start(String id) => _serial(() async {
    final updated = policy.start(progress, id);
    if (identical(updated, progress)) return;
    await repository.save(childId, updated);
    progress = updated;
    notifyListeners();
  });

  Future<void> finish({
    required String levelId,
    required String sessionId,
    required bool levelComplete,
  }) => _serial(() async {
    final updated = policy.finish(
      progress,
      levelId: levelId,
      sessionId: sessionId,
      levelComplete: levelComplete,
    );
    if (identical(updated, progress)) return;
    await repository.save(childId, updated);
    progress = updated;
    error = null;
    notifyListeners();
  });

  /// Applies durable progression eligibility after an interrupted write.
  /// Legacy adaptive data belongs only to the temporary child until migration.
  Future<void> recover(
    AdaptiveProgressRepository adaptive, {
    SessionResultPersistence? results,
  }) async {
    if (!allowUnscopedRecovery) return;
    // Results are newest-first in storage; process them oldest-first so a
    // recovered completion can unlock the next level before its result applies.
    if (results != null) {
      final pending = (await results.loadResults()).reversed;
      final states = await adaptive.loadAll();
      for (final result in pending) {
        if (LevelCatalog.byId(result.levelId) == null ||
            progress.statusOf(result.levelId) == LevelProgressStatus.locked) {
          continue;
        }
        final matching = states.where(
          (state) => state.levelId == result.levelId,
        );
        final stored = matching.isEmpty
            ? AdaptiveProgressState.empty
            : matching.first;
        final levelComplete =
            result.levelComplete ??
            (stored.latestSessionId == result.sessionId &&
                    stored.hasProcessed(result.sessionId)
                ? stored.latestLevelComplete
                : null);
        // Legacy session results did not persist eligibility. Only the
        // matching latest adaptive record is a safe fallback; never recreate
        // an assessment from answer evidence in the progression layer.
        if (levelComplete == null) continue;
        await finish(
          levelId: result.levelId,
          sessionId: result.sessionId,
          levelComplete: levelComplete,
        );
      }
    }
    final states = await adaptive.loadAll();
    for (final state in states) {
      final sessionId = state.latestSessionId;
      if (sessionId == null ||
          LevelCatalog.byId(state.levelId) == null ||
          progress.statusOf(state.levelId) == LevelProgressStatus.locked) {
        continue;
      }
      await finish(
        levelId: state.levelId,
        sessionId: sessionId,
        levelComplete: state.latestLevelComplete,
      );
    }
  }
}
