import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:adaptive_math_adventure/family/family_module.dart';
import 'package:adaptive_math_adventure/progress/level_progression_service.dart';
import 'package:adaptive_math_adventure/persistence/local_level_progress_repository.dart';
import 'package:adaptive_math_adventure/screens/level_selection_screen.dart';
import 'package:adaptive_math_adventure/screens/session_results_screen.dart';
import 'package:adaptive_math_adventure/navigation/app_router.dart';
import 'package:adaptive_math_adventure/persistence/adaptive_progress_repository.dart';
import 'package:adaptive_math_adventure/progress/session_history_controller.dart';
import 'package:adaptive_math_adventure/family/data/child_data_module.dart';
import 'package:adaptive_math_adventure/family/data/key_value_store.dart';
import 'package:adaptive_math_adventure/progress/child_data_gate.dart';
import 'package:adaptive_math_adventure/content/question_repository.dart';
import 'package:adaptive_math_adventure/content/level_catalog.dart';
import 'package:adaptive_math_adventure/domain/adaptive_assessment.dart';
import 'package:adaptive_math_adventure/domain/level_progression.dart';
import 'package:adaptive_math_adventure/persistence/local_adaptive_progress_repository.dart';
import 'package:adaptive_math_adventure/persistence/local_session_result_persistence.dart';
import 'package:adaptive_math_adventure/session/adaptive_session_planner.dart';
import 'package:adaptive_math_adventure/domain/session_result.dart';
import 'package:adaptive_math_adventure/persistence/session_result_persistence.dart';
import 'package:adaptive_math_adventure/session/session_controller.dart';

class PendingResults implements SessionResultPersistence {
  final SessionResultPersistence? backing;
  PendingResults({this.backing});
  final entered = Completer<void>();
  final resume = Completer<void>();
  final saved = <SessionResult>[];
  @override
  Future<List<SessionResult>> loadResults() async =>
      backing == null ? List.of(saved) : backing!.loadResults();
  @override
  Future<void> saveResult(SessionResult result) async {
    if (!entered.isCompleted) entered.complete();
    await resume.future;
    if (backing == null) {
      saved.add(result);
    } else {
      await backing!.saveResult(result);
    }
  }
}

void main() {
  test(
    'scoped snapshot reset and restore preserve another child and legacy',
    () async {
      final store = InMemoryKeyValueStore();
      var child = 'first';
      final module = ActiveChildDataModule(store, () => child);
      final first = module.ownedStorageKeys;
      for (final key in first) {
        await store.write(key, key);
      }
      await store.write('adaptiveMathAdventure.learningProgress.v1', 'legacy');
      child = 'second';
      final second = module.ownedStorageKeys;
      for (final key in second) {
        await store.write(key, key);
      }
      child = 'first';
      final snapshot = (await module.exportSnapshot())!;
      await module.clear();
      for (final key in first) {
        expect(await store.read(key), isNull);
      }
      for (final key in second) {
        expect(await store.read(key), key);
      }
      expect(
        await store.read('adaptiveMathAdventure.learningProgress.v1'),
        'legacy',
      );
      await module.restoreSnapshot(snapshot);
      expect((jsonDecode(snapshot) as Map).length, 3);
      for (final key in first) {
        expect(await store.read(key), key);
      }
    },
  );

  test('reset waits for pending writes and invalidates old sessions', () async {
    final gate = ChildDataGate();
    final started = Completer<void>();
    final resume = Completer<void>();
    final data = <String>[];
    final oldGeneration = gate.generation;
    final write = gate.run(() async {
      started.complete();
      await resume.future;
      data.add('saved');
    });
    await started.future;
    final reset = gate.invalidateAndRun(() async {
      data.clear();
    });
    expect(gate.generation, isNot(oldGeneration));
    resume.complete();
    await write;
    await reset;
    expect(data, isEmpty);
  });
  test(
    'a session finalizing during reset cannot recreate cleared results',
    () async {
      SharedPreferences.setMockInitialValues({});
      final gate = ChildDataGate();
      final store = SharedPreferencesKeyValueStore();
      late final FamilyModule family;
      family = FamilyModule.local(
        preferences: store,
        secureStore: InMemoryKeyValueStore(),
        dataGate: gate,
        childDataModules: [
          ActiveChildDataModule(
            store,
            () => family.controller.profile?.childId,
          ),
        ],
      );
      await family.start();
      await family.controller.completeSetup(
        nickname: 'Test',
        age: 7,
        pin: '1234',
      );
      final results = PendingResults(
        backing: LocalSessionResultPersistence(
          childId: family.controller.profile!.childId,
        ),
      );
      final controller = SessionController(
        questionRepository: QuestionRepository(),
        persistence: results,
        dataGate: gate,
      );
      await controller.startSession('level-01');
      for (var i = 0; i < 4; i++) {
        controller.submitAnswer(controller.currentQuestion!.correctAnswer);
        await controller.advance();
      }
      controller.submitAnswer(controller.currentQuestion!.correctAnswer);
      final finishing = controller.advance();
      await results.entered.future;
      final resetting = family.controller.resetProgress();
      results.resume.complete();
      await finishing;
      await resetting;
      expect(await results.loadResults(), isEmpty);
      await controller.retryFinalization();
      expect(await results.loadResults(), isEmpty);
      expect(controller.persistenceError, contains('invalidated'));
      controller.dispose();
    },
  );
  testWidgets('family reset and restore refresh the unlocked level map', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final gate = ChildDataGate();
    final store = SharedPreferencesKeyValueStore();
    late final FamilyModule family;
    family = FamilyModule.local(
      preferences: store,
      secureStore: InMemoryKeyValueStore(),
      dataGate: gate,
      childDataModules: [
        ActiveChildDataModule(store, () => family.controller.profile?.childId),
      ],
    );
    await family.start();
    await family.controller.completeSetup(
      nickname: 'Test',
      age: 7,
      pin: '1234',
    );
    final childId = family.controller.profile!.childId;
    expect(childId, isNotEmpty);
    final progression = LevelProgressionService(
      childId: childId,
      repository: LocalLevelProgressRepository(),
    );
    await progression.load();
    final adaptive = LocalAdaptiveProgressRepository(childId: childId);
    final results = LocalSessionResultPersistence(childId: childId);
    var now = DateTime.utc(2026);
    final controller = SessionController(
      questionRepository: QuestionRepository(),
      persistence: results,
      adaptiveProgressRepository: adaptive,
      progression: progression,
      dataGate: gate,
      clock: () {
        now = now.add(const Duration(seconds: 1));
        return now;
      },
    );
    final level = LevelCatalog.byId('level-01')!;
    for (
      var n = 0;
      n < 12 &&
          progression.progress.statusOf(level.id) !=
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
      for (var i = 0; i < 5; i++) {
        controller.submitAnswer(controller.currentQuestion!.correctAnswer);
        await controller.advance();
      }
      if (n == 0) {
        final historyView = SessionHistoryController(results, adaptive);
        await historyView.load();
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: progression),
              ChangeNotifierProvider.value(value: historyView),
            ],
            child: MaterialApp(
              home: SessionResultsScreen(
                sessionContext: {
                  'sessionId': controller.result!.sessionId,
                  'replay': false,
                },
              ),
            ),
          ),
        );
        expect(
          find.text('Aferin! Pratik yapmaya devam edebilirsin.'),
          findsOneWidget,
        );
        expect(find.text('2. seviyeye geç'), findsNothing);
      }
    }
    expect(controller.assessmentDecision!.levelComplete, isTrue);
    final qualifiedHistory = SessionHistoryController(results, adaptive);
    await qualifiedHistory.load();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: progression),
          ChangeNotifierProvider.value(value: qualifiedHistory),
        ],
        child: MaterialApp(
          home: SessionResultsScreen(
            sessionContext: {
              'sessionId': controller.result!.sessionId,
              'replay': false,
            },
          ),
        ),
      ),
    );
    expect(find.text('Harika! Seviyeyi tamamladın.'), findsOneWidget);
    expect(find.text('2. seviyeye geç'), findsOneWidget);
    await controller.startSession('level-01');
    for (var i = 0; i < 5; i++) {
      controller.submitAnswer(controller.currentQuestion!.correctAnswer);
      await controller.advance();
    }
    await qualifiedHistory.load();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: progression),
          ChangeNotifierProvider.value(value: qualifiedHistory),
        ],
        child: MaterialApp(
          home: SessionResultsScreen(
            sessionContext: {
              'sessionId': controller.result!.sessionId,
              'replay': true,
            },
          ),
        ),
      ),
    );
    expect(find.text('Harika! Bu seviyeyi tekrar tamamladın.'), findsOneWidget);
    expect(find.text('2. seviyeye geç'), findsNothing);
    await progression.load();
    expect((await results.loadResults()), isNotEmpty);
    expect((await adaptive.loadAll()), isNotEmpty);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: progression,
        child: const MaterialApp(home: LevelSelectionScreen()),
      ),
    );
    expect(find.text('Nesneleri say.'), findsOneWidget);
    expect(progression.canLaunch('level-02'), isTrue);
    await family.controller.resetProgress();
    await progression.load();
    await tester.pump();
    expect(find.text('Nesneleri say.'), findsNothing);
    final entry = family.controller.trashEntries.single;
    await family.controller.restoreFromTrash(entry.id);
    await progression.load();
    await tester.pump();
    expect(find.text('Nesneleri say.'), findsOneWidget);
    expect(progression.canLaunch('level-02'), isTrue);
    final level2 = LevelCatalog.byId('level-02')!;
    final plan2 = const AdaptiveSessionPlanner().plan(
      level: level2,
      questionBank: QuestionRepository().questionsFor(level2),
      previousMastery: 0,
      recommendedDifficulty: AdaptiveDifficulty.easy,
      focusSkill: null,
      recentQuestionIds: const [],
      randomSeed: 42,
    );
    expect(plan2.questions, hasLength(5));
    await controller.startPlannedSession(level2.id, plan2.questions);
    expect(controller.status, SessionStatus.active);
    for (var i = 0; i < 5; i++) {
      controller.submitAnswer(controller.currentQuestion!.correctAnswer);
      await controller.advance();
    }
    expect(controller.result!.levelId, 'level-02');
    expect(controller.result!.correctCount, 5);
    controller.dispose();
  });
  testWidgets('family child can select Level 1 and start a planned session', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final gate = ChildDataGate();
    final store = SharedPreferencesKeyValueStore();
    late final FamilyModule family;
    family = FamilyModule.local(
      preferences: store,
      secureStore: InMemoryKeyValueStore(),
      dataGate: gate,
      childDataModules: [
        ActiveChildDataModule(store, () => family.controller.profile?.childId),
      ],
    );
    await family.start();
    await family.controller.completeSetup(
      nickname: 'Test',
      age: 7,
      pin: '1234',
    );
    family.controller.enterChildMode();
    final id = family.controller.profile!.childId;
    final results = LocalSessionResultPersistence(childId: id);
    final adaptive = LocalAdaptiveProgressRepository(childId: id);
    final progression = LevelProgressionService(
      childId: id,
      repository: LocalLevelProgressRepository(),
      allowUnscopedRecovery: true,
    );
    await progression.load();
    final history = SessionHistoryController(results, adaptive);
    await history.load();
    final router = createAppRouter(
      family: family.navigation,
      initialLocation: '/levels',
    );
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ...family.providers,
          Provider<ChildDataGate>.value(value: gate),
          Provider<SessionResultPersistence>.value(value: results),
          Provider<AdaptiveProgressRepository>.value(value: adaptive),
          ChangeNotifierProvider.value(value: progression),
          ChangeNotifierProvider.value(value: history),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    router.go('/play/level-02');
    await tester.pumpAndSettle();
    expect(
      find.textContaining('unknown, locked, or not available yet'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('level-1')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Question 1 of 5'), findsOneWidget);
    router.dispose();
  });
}
