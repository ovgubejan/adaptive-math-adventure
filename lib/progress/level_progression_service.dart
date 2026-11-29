import 'package:flutter/foundation.dart';
import '../content/level_catalog.dart';
import '../domain/level_progression.dart';
import '../persistence/adaptive_progress_repository.dart';
import '../persistence/level_progress_repository.dart';
import '../persistence/session_result_persistence.dart';
import '../domain/adaptive_assessment.dart';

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

  /// Retries the most recent durable assessment after an interrupted write.
  /// Legacy adaptive data belongs only to the temporary child until migration.
  Future<void> recover(
    AdaptiveProgressRepository adaptive, {
    SessionResultPersistence? results,
  }) async {
    if (!allowUnscopedRecovery) return;
    // Finish any saved results whose adaptive write was interrupted, oldest first.
    if (results != null) {
      final pending = (await results.loadResults()).reversed;
      for (final result in pending) {
        if (LevelCatalog.byId(result.levelId) == null ||
            progress.statusOf(result.levelId) == LevelProgressStatus.locked) {
          continue;
        }
        final states = await adaptive.loadAll();
        final matching = states.where(
          (state) => state.levelId == result.levelId,
        );
        final stored = matching.isEmpty
            ? AdaptiveProgressState.empty
            : matching.first;
        if (stored.hasProcessed(result.sessionId)) continue;
        final completed = {
          for (final state in states) ...state.completedLevelIds,
        };
        final historical = stored.levelId.isEmpty
            ? AdaptiveProgressState(
                levelId: result.levelId,
                mastery: 0,
                currentDifficulty: AdaptiveDifficulty.easy,
                completedSessionCount: 0,
                recentSessionScores: const [],
                masterySnapshots: const [],
                skillPerformance: const {},
                completedSessionIds: const [],
                successfulMediumSessionCount: 0,
                completedLevelIds: completed.toList(),
              )
            : stored.copyWith(completedLevelIds: completed.toList());
        final decision = const AdaptiveAssessmentEngine().evaluate(
          result,
          historicalState: historical,
        );
        await adaptive.save(decision.updatedState);
        await finish(
          levelId: result.levelId,
          sessionId: result.sessionId,
          levelComplete: decision.levelComplete,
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
