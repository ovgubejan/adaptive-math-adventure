import 'package:adaptive_math_adventure/content/level_catalog.dart';
import 'package:adaptive_math_adventure/content/question_repository.dart';
import 'package:adaptive_math_adventure/domain/adaptive_assessment.dart';
import 'package:adaptive_math_adventure/domain/level_progression.dart';
import 'package:adaptive_math_adventure/domain/session_result.dart';
import 'package:adaptive_math_adventure/persistence/session_result_persistence.dart';
import 'package:adaptive_math_adventure/persistence/level_progress_repository.dart';
import 'package:adaptive_math_adventure/persistence/local_level_progress_repository.dart';
import 'package:adaptive_math_adventure/persistence/local_session_result_persistence.dart';
import 'package:adaptive_math_adventure/persistence/memory_adaptive_progress_repository.dart';
import 'package:adaptive_math_adventure/progress/level_progression_service.dart';
import 'package:adaptive_math_adventure/screens/level_selection_screen.dart';
import 'package:adaptive_math_adventure/session/adaptive_session_planner.dart';
import 'package:adaptive_math_adventure/session/session_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FailingRepository implements LevelProgressRepository {
  final LevelProgressRepository inner;
  bool fail = false;
  FailingRepository(this.inner);
  @override
  Future<LevelProgress?> load(String childId) => inner.load(childId);
  @override
  Future<void> save(String childId, LevelProgress progress) async {
    if (fail) throw StateError('test failure');
    await inner.save(childId, progress);
  }
}

class FailingResults implements SessionResultPersistence {
  final LocalSessionResultPersistence inner = LocalSessionResultPersistence();
  bool fail = false;
  @override
  Future<List<SessionResult>> loadResults() => inner.loadResults();
  @override
  Future<void> saveResult(SessionResult result) async {
    if (fail) throw StateError('result failure');
    await inner.saveResult(result);
  }
}

class FailingAdaptive extends MemoryAdaptiveProgressRepository {
  bool fail = false;
  @override
  Future<void> save(AdaptiveProgressState state) async {
    if (fail) throw StateError('assessment failure');
    await super.save(state);
  }
}

class CountingAdaptive extends MemoryAdaptiveProgressRepository {
  int saves = 0;

  @override
  Future<void> save(AdaptiveProgressState state) async {
    saves++;
    await super.save(state);
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'policy handles retry, completion, replay, unknown levels and last level',
    () {
      const policy = LevelProgressionPolicy();
      var p = policy.initial();
      expect(p.statusOf('level-01'), LevelProgressStatus.available);
      expect(p.statusOf('level-02'), LevelProgressStatus.locked);
      expect(
        p.levels.values.where((s) => s == LevelProgressStatus.available),
        hasLength(1),
      );
      p = policy.start(p, 'level-01');
      expect(p.statusOf('level-01'), LevelProgressStatus.inProgress);
      p = policy.finish(
        p,
        levelId: 'level-01',
        sessionId: 'a',
        levelComplete: false,
      );
      expect(p.statusOf('level-01'), LevelProgressStatus.available);
      expect(p.statusOf('level-02'), LevelProgressStatus.locked);
      p = policy.finish(
        p,
        levelId: 'level-01',
        sessionId: 'b',
        levelComplete: true,
      );
      expect(p.statusOf('level-01'), LevelProgressStatus.completed);
      expect(p.statusOf('level-02'), LevelProgressStatus.available);
      p = policy.start(p, 'level-01');
      p = policy.finish(
        p,
        levelId: 'level-01',
        sessionId: 'c',
        levelComplete: false,
      );
      expect(p.statusOf('level-01'), LevelProgressStatus.completed);
      expect(p.statusOf('level-02'), LevelProgressStatus.available);
      expect(() => policy.start(p, 'unknown'), throwsArgumentError);
      expect(
        () => policy.finish(
          p,
          levelId: 'unknown',
          sessionId: 'x',
          levelComplete: true,
        ),
        throwsArgumentError,
      );
      final last = LevelProgress(
        levels: {...p.levels, 'level-25': LevelProgressStatus.available},
        processedSessionIds: p.processedSessionIds,
      );
      final done = policy.finish(
        last,
        levelId: 'level-25',
        sessionId: 'last',
        levelComplete: true,
      );
      expect(done.statusOf('level-25'), LevelProgressStatus.completed);
      expect(done.levels, hasLength(25));
    },
  );

  test(
    'child isolation, duplicate after reload and write failure retry',
    () async {
      final repo = FailingRepository(LocalLevelProgressRepository());
      final a = LevelProgressionService(childId: 'a', repository: repo);
      final b = LevelProgressionService(childId: 'b', repository: repo);
      await a.load();
      await b.load();
      await a.start('level-01');
      repo.fail = true;
      await expectLater(
        a.finish(levelId: 'level-01', sessionId: 'one', levelComplete: true),
        throwsStateError,
      );
      expect(a.progress.statusOf('level-02'), LevelProgressStatus.locked);
      repo.fail = false;
      await a.finish(
        levelId: 'level-01',
        sessionId: 'one',
        levelComplete: true,
      );
      final reload = LevelProgressionService(childId: 'a', repository: repo);
      await reload.load();
      final before = reload.progress;
      await reload.finish(
        levelId: 'level-01',
        sessionId: 'one',
        levelComplete: true,
      );
      expect(identical(before, reload.progress), isTrue);
      expect(
        reload.progress.statusOf('level-02'),
        LevelProgressStatus.available,
      );
      expect(b.progress.statusOf('level-02'), LevelProgressStatus.locked);
      expect(reload.canLaunch('level-02'), isTrue);
      expect(reload.canLaunch('unknown'), isFalse);
    },
  );

  test('recovery consumes persisted eligibility and is idempotent', () async {
    final results = LocalSessionResultPersistence();
    final adaptive = CountingAdaptive();
    final progression = LevelProgressionService(
      childId: 'recovery',
      repository: LocalLevelProgressRepository(),
      allowUnscopedRecovery: true,
    );
    await progression.load();
    await results.saveResult(
      SessionResult(
        sessionId: 'durable-completion',
        levelId: 'level-01',
        startedAt: DateTime.utc(2026),
        completedAt: DateTime.utc(2026, 1, 1, 0, 1),
        evidence: const [],
        levelComplete: true,
      ),
    );

    await progression.recover(adaptive, results: results);
    expect(
      progression.progress.statusOf('level-01'),
      LevelProgressStatus.completed,
    );
    expect(
      progression.progress.statusOf('level-02'),
      LevelProgressStatus.available,
    );
    expect(adaptive.saves, 0);
    final recovered = progression.progress;
    await progression.recover(adaptive, results: results);
    expect(identical(progression.progress, recovered), isTrue);
    expect(progression.progress.processedSessionIds, {'durable-completion'});
    expect(
      progression.progress.statusOf('level-03'),
      LevelProgressStatus.locked,
    );
    expect(adaptive.saves, 0);
  });

  test(
    'legacy recovery uses matching persisted adaptive eligibility',
    () async {
      final results = LocalSessionResultPersistence();
      final adaptive = CountingAdaptive();
      await adaptive.save(
        const AdaptiveProgressState(
          levelId: 'level-01',
          mastery: 75,
          currentDifficulty: AdaptiveDifficulty.medium,
          completedSessionCount: 2,
          recentSessionScores: [75, 80],
          masterySnapshots: [],
          skillPerformance: {},
          completedSessionIds: ['legacy-session'],
          successfulMediumSessionCount: 1,
          completedLevelIds: ['level-01'],
          latestSessionId: 'legacy-session',
          latestLevelComplete: true,
        ),
      );
      await results.saveResult(
        SessionResult(
          sessionId: 'legacy-session',
          levelId: 'level-01',
          startedAt: DateTime.utc(2026),
          completedAt: DateTime.utc(2026, 1, 1, 0, 1),
          evidence: const [],
        ),
      );
      final progression = LevelProgressionService(
        childId: 'legacy-recovery',
        repository: LocalLevelProgressRepository(),
        allowUnscopedRecovery: true,
      );
      await progression.load();
      await progression.recover(adaptive, results: results);
      expect(
        progression.progress.statusOf('level-02'),
        LevelProgressStatus.available,
      );
      expect(adaptive.saves, 1);
    },
  );

  test(
    'both session entry points reject unknown, locked and unavailable levels',
    () async {
      final progression = LevelProgressionService(
        childId: 'guard',
        repository: LocalLevelProgressRepository(),
      );
      await progression.load();
      final controller = SessionController(
        questionRepository: QuestionRepository(),
        persistence: LocalSessionResultPersistence(),
        progression: progression,
      );
      for (final id in ['unknown', 'level-02']) {
        await controller.startSession(id);
        expect(controller.status, SessionStatus.failed);
        await controller.startPlannedSession(id, const []);
        expect(controller.status, SessionStatus.failed);
      }
      await progression.finish(
        levelId: 'level-01',
        sessionId: 'qualified',
        levelComplete: true,
      );
      await controller.startSession('level-02');
      expect(controller.status, SessionStatus.active);
      await controller.startPlannedSession('level-02', const []);
      expect(controller.status, SessionStatus.failed);
      controller.dispose();
    },
  );

  for (final failedWrite in ['result', 'assessment', 'progression']) {
    test(
      'finalization retries a failed $failedWrite write without duplicate assessment',
      () async {
        final results = FailingResults();
        final adaptive = FailingAdaptive();
        final repo = FailingRepository(LocalLevelProgressRepository());
        final progression = LevelProgressionService(
          childId: failedWrite,
          repository: repo,
        );
        await progression.load();
        final controller = SessionController(
          questionRepository: QuestionRepository(),
          persistence: results,
          adaptiveProgressRepository: adaptive,
          progression: progression,
        );
        await controller.startSession('level-01');
        results.fail = failedWrite == 'result';
        adaptive.fail = failedWrite == 'assessment';
        repo.fail = failedWrite == 'progression';
        for (var i = 0; i < 5; i++) {
          controller.submitAnswer(controller.currentQuestion!.correctAnswer);
          await controller.advance();
        }
        final sessionId = controller.result!.sessionId;
        expect(
          controller.persistenceError ??
              controller.assessmentError ??
              controller.progressionError,
          isNotNull,
        );
        if (failedWrite == 'result') expect(await adaptive.loadAll(), isEmpty);
        results.fail = false;
        adaptive.fail = false;
        repo.fail = false;
        await controller.retryFinalization();
        expect(
          controller.persistenceError ??
              controller.assessmentError ??
              controller.progressionError,
          isNull,
        );
        await controller.retryFinalization();
        expect((await results.loadResults()), hasLength(1));
        expect((await adaptive.loadAll()).single.completedSessionCount, 1);
        final reloaded = LevelProgressionService(
          childId: failedWrite,
          repository: repo,
        );
        await reloaded.load();
        expect(reloaded.progress.processedSessionIds, {sessionId});
        expect(
          reloaded.progress.statusOf('level-01'),
          LevelProgressStatus.available,
        );
        expect(
          reloaded.progress.statusOf('level-02'),
          LevelProgressStatus.locked,
        );
        controller.dispose();
      },
    );
  }

  testWidgets('real assessment unlocks map and recovery survives reload', (
    tester,
  ) async {
    final resultStore = LocalSessionResultPersistence();
    final adaptive = MemoryAdaptiveProgressRepository();
    final repo = FailingRepository(LocalLevelProgressRepository());
    final progression = LevelProgressionService(
      childId: 'demo',
      repository: repo,
      allowUnscopedRecovery: true,
    );
    await progression.load();
    var now = DateTime.utc(2026);
    final controller = SessionController(
      questionRepository: QuestionRepository(),
      persistence: resultStore,
      adaptiveProgressRepository: adaptive,
      progression: progression,
      clock: () {
        now = now.add(const Duration(seconds: 1));
        return now;
      },
    );
    final level = LevelCatalog.byId('level-01')!;
    for (
      var n = 0;
      n < 12 &&
          progression.progress.statusOf('level-01') !=
              LevelProgressStatus.completed;
      n++
    ) {
      final states = await adaptive.loadAll();
      final history = states.isEmpty
          ? AdaptiveProgressState.empty
          : states.first;
      final plan = const AdaptiveSessionPlanner().plan(
        level: level,
        questionBank: QuestionRepository().questionsFor(level),
        previousMastery: history.mastery,
        recommendedDifficulty: history.completedSessionCount == 0
            ? AdaptiveDifficulty.easy
            : history.currentDifficulty,
        focusSkill: history.latestFocusSkill,
        recentQuestionIds: history.recentQuestionIds,
        randomSeed: n,
      );
      await controller.startPlannedSession(level.id, plan.questions);
      expect(controller.status, SessionStatus.active);
      for (var i = 0; i < 5; i++) {
        controller.submitAnswer(controller.currentQuestion!.correctAnswer);
        if (i == 4 && n > 0) repo.fail = true;
        await controller.advance();
      }
      if (controller.progressionError != null) {
        repo.fail = false;
        // Simulate termination after the durable assessment and before progression.
        final recovered = LevelProgressionService(
          childId: 'demo',
          repository: repo,
          allowUnscopedRecovery: true,
        );
        await recovered.load();
        await recovered.recover(adaptive, results: resultStore);
        await progression.load();
      }
    }
    expect(controller.assessmentDecision!.levelComplete, isTrue);
    expect(
      progression.progress.statusOf('level-02'),
      LevelProgressStatus.available,
    );
    final reloaded = LevelProgressionService(
      childId: 'demo',
      repository: repo,
      allowUnscopedRecovery: true,
    );
    await reloaded.load();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: reloaded,
        child: const MaterialApp(home: LevelSelectionScreen()),
      ),
    );
    expect(find.text('Nesneleri say.'), findsOneWidget);
    expect(reloaded.canLaunch('level-02'), isTrue);
    final anotherChild = LevelProgressionService(
      childId: 'another-child',
      repository: repo,
    );
    await anotherChild.load();
    await anotherChild.recover(adaptive, results: resultStore);
    expect(
      anotherChild.progress.statusOf('level-02'),
      LevelProgressStatus.locked,
    );
    controller.dispose();
  });
}
