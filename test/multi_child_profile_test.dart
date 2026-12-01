import 'dart:convert';

import 'package:adaptive_math_adventure/domain/adaptive_assessment.dart';
import 'package:adaptive_math_adventure/domain/level_progression.dart';
import 'package:adaptive_math_adventure/domain/session_result.dart';
import 'package:adaptive_math_adventure/family/data/child_data_module.dart';
import 'package:adaptive_math_adventure/family/data/key_value_store.dart';
import 'package:adaptive_math_adventure/family/data/local_family_repositories.dart';
import 'package:adaptive_math_adventure/family/domain/child_profile.dart';
import 'package:adaptive_math_adventure/family/family_module.dart';
import 'package:adaptive_math_adventure/family/screens/parent_settings_screen.dart';
import 'package:adaptive_math_adventure/persistence/local_adaptive_progress_repository.dart';
import 'package:adaptive_math_adventure/persistence/local_level_progress_repository.dart';
import 'package:adaptive_math_adventure/persistence/local_screen_time_repository.dart';
import 'package:adaptive_math_adventure/persistence/local_session_result_persistence.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'legacy single profile migrates with its ID and active selection',
    () async {
      final legacy = <String, Object?>{
        'childId': 'legacy-child-id',
        'nickname': 'Legacy',
        'age': 6,
        'createdAt': DateTime.utc(2026, 1, 2).toIso8601String(),
        'updatedAt': DateTime.utc(2026, 1, 2).toIso8601String(),
      };
      final store = InMemoryKeyValueStore({
        LocalChildProfileRepository.storageKey: jsonEncode(legacy),
        LocalChildProfileRepository.activeChildIdStorageKey: 'missing-id',
      });
      final profile = await LocalChildProfileRepository(store).load();

      expect(profile?.childId, 'legacy-child-id');
      expect(profile?.parentId, isNotEmpty);
      expect(profile?.avatar, ChildProfile.defaultAvatar);
      expect(
        await store.read(LocalChildProfileRepository.activeChildIdStorageKey),
        'legacy-child-id',
      );
      expect(
        await store.read(LocalChildProfileRepository.profilesStorageKey),
        isNotNull,
      );
      expect(
        await store.read(LocalChildProfileRepository.storageKey),
        isNotNull,
      );

      final reopened = LocalChildProfileRepository(store);
      expect((await reopened.loadAll()).single.childId, 'legacy-child-id');
      expect(await reopened.loadActiveChildId(), 'legacy-child-id');
    },
  );

  test(
    'parent can create, select and persist duplicate-nickname profiles',
    () async {
      final preferences = InMemoryKeyValueStore();
      final secure = InMemoryKeyValueStore();
      final family = FamilyModule.local(
        preferences: preferences,
        secureStore: secure,
      );
      await family.start();
      await family.controller.completeSetup(
        nickname: 'Ali',
        age: 6,
        pin: '1234',
      );
      final firstId = family.controller.activeChildId!;

      await expectLater(
        family.controller.createChildProfile(nickname: 'Ali', age: 7),
        throwsStateError,
      );
      await family.controller.unlockParent('1234');
      final second = await family.controller.createChildProfile(
        nickname: 'Ali',
        age: 7,
        avatar: 'avatar_2',
      );
      expect(second.childId, isNot(firstId));
      expect(second.parentId, family.controller.profile!.parentId);
      expect(family.controller.activeChildId, firstId);
      expect(family.controller.profiles, hasLength(2));
      expect(family.controller.profiles.map((profile) => profile.nickname), [
        'Ali',
        'Ali',
      ]);

      expect(await family.controller.selectChildProfile('unknown-id'), isFalse);
      expect(family.controller.activeChildId, firstId);
      expect(
        await family.controller.selectChildProfile(second.childId),
        isTrue,
      );
      expect(family.controller.activeChildId, second.childId);

      final reopened = FamilyModule.local(
        preferences: preferences,
        secureStore: secure,
      );
      await reopened.start();
      expect(reopened.controller.profiles, hasLength(2));
      expect(reopened.controller.activeChildId, second.childId);
      expect(reopened.controller.profile?.nickname, 'Ali');
    },
  );

  testWidgets('parent settings adds and switches child profiles', (
    tester,
  ) async {
    final family = FamilyModule.local(
      preferences: InMemoryKeyValueStore(),
      secureStore: InMemoryKeyValueStore(),
    );
    await family.start();
    await family.controller.completeSetup(
      nickname: 'Mina',
      age: 6,
      pin: '1234',
    );
    await family.controller.unlockParent('1234');
    final firstId = family.controller.activeChildId!;

    await tester.pumpWidget(
      MultiProvider(
        providers: [...family.providers],
        child: const MaterialApp(home: ParentSettingsScreen()),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('settings-add-child-profile')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('new-profile-nickname')),
      'Mina',
    );
    await tester.tap(find.byKey(const ValueKey('age-7')));
    await tester.tap(find.byKey(const ValueKey('new-profile-avatar_2')));
    await tester.tap(find.byKey(const ValueKey('new-profile-save')));
    await tester.pumpAndSettle();

    expect(family.controller.profiles, hasLength(2));
    final second = family.controller.profiles.last;
    expect(second.nickname, 'Mina');
    expect(second.childId, isNot(firstId));
    await tester.tap(find.byKey(ValueKey('profile-select-${second.childId}')));
    await tester.pumpAndSettle();
    expect(family.controller.activeChildId, second.childId);
    expect(find.text('Etkin'), findsOneWidget);
  });

  test(
    'progress, session, mastery and screen time stay child-scoped',
    () async {
      final store = SharedPreferencesKeyValueStore();
      final secure = InMemoryKeyValueStore();
      late final FamilyModule family;
      family = FamilyModule.local(
        preferences: store,
        secureStore: secure,
        childDataModules: [
          ActiveChildDataModule(store, () => family.controller.activeChildId),
        ],
      );
      await family.start();
      await family.controller.completeSetup(nickname: 'A', age: 6, pin: '1234');
      final childA = family.controller.activeChildId!;
      await family.controller.unlockParent('1234');
      final childB = (await family.controller.createChildProfile(
        nickname: 'B',
        age: 7,
      )).childId;

      const policy = LevelProgressionPolicy();
      final completedA = policy.finish(
        policy.initial(),
        levelId: 'level-01',
        sessionId: 'session-a',
        levelComplete: true,
      );
      final incompleteB = policy.initial();
      final progression = LocalLevelProgressRepository();
      await progression.save(childA, completedA);
      await progression.save(childB, incompleteB);

      final masteryA = LocalAdaptiveProgressRepository(childId: childA);
      final masteryB = LocalAdaptiveProgressRepository(childId: childB);
      await masteryA.save(_adaptiveState(82, 'session-a'));
      await masteryB.save(_adaptiveState(24, 'session-b'));
      final resultsA = LocalSessionResultPersistence(childId: childA);
      final resultsB = LocalSessionResultPersistence(childId: childB);
      await resultsA.saveResult(_result('session-a'));
      await resultsB.saveResult(_result('session-b'));
      final screenTime = LocalScreenTimeRepository(store: store);
      await screenTime.saveUsedTime(
        childA,
        DateTime(2026, 1, 2),
        const Duration(minutes: 9),
      );
      await screenTime.saveUsedTime(
        childB,
        DateTime(2026, 1, 2),
        const Duration(minutes: 2),
      );

      expect(
        (await progression.load(childA))!.statusOf('level-02'),
        LevelProgressStatus.available,
      );
      expect(
        (await progression.load(childB))!.statusOf('level-02'),
        LevelProgressStatus.locked,
      );
      expect((await masteryA.loadAll()).single.mastery, 82);
      expect((await masteryB.loadAll()).single.mastery, 24);
      expect((await resultsA.loadResults()).single.sessionId, 'session-a');
      expect((await resultsB.loadResults()).single.sessionId, 'session-b');
      expect(
        await screenTime.loadUsedTime(childA, DateTime(2026, 1, 2)),
        const Duration(minutes: 9),
      );
      expect(
        await screenTime.loadUsedTime(childB, DateTime(2026, 1, 2)),
        const Duration(minutes: 2),
      );

      expect(await family.controller.selectChildProfile(childB), isTrue);
      final activeId = family.controller.activeChildId!;
      expect(activeId, childB);
      expect(
        (await LocalSessionResultPersistence(
          childId: activeId,
        ).loadResults()).single.sessionId,
        'session-b',
      );
      expect(
        (await LocalAdaptiveProgressRepository(
          childId: activeId,
        ).loadAll()).single.mastery,
        24,
      );
      expect(
        await screenTime.loadUsedTime(activeId, DateTime(2026, 1, 2)),
        const Duration(minutes: 2),
      );

      await LocalSessionResultPersistence(
        childId: activeId,
      ).saveResult(_result('session-b-next'));
      await LocalAdaptiveProgressRepository(
        childId: activeId,
      ).save(_adaptiveState(90, 'session-b-next'));
      await screenTime.saveUsedTime(
        activeId,
        DateTime(2026, 1, 2),
        const Duration(minutes: 5),
      );
      await progression.save(
        childB,
        policy.finish(
          incompleteB,
          levelId: 'level-01',
          sessionId: 'session-b-next',
          levelComplete: true,
        ),
      );
      expect((await resultsA.loadResults()).single.sessionId, 'session-a');
      expect((await masteryA.loadAll()).single.mastery, 82);
      expect(
        await screenTime.loadUsedTime(childA, DateTime(2026, 1, 2)),
        const Duration(minutes: 9),
      );
      expect(
        (await progression.load(childA))!.statusOf('level-02'),
        LevelProgressStatus.available,
      );

      late final FamilyModule reopened;
      reopened = FamilyModule.local(
        preferences: store,
        secureStore: secure,
        childDataModules: [
          ActiveChildDataModule(
            store,
            () => reopened.controller.activeChildId,
            childIds: () =>
                reopened.controller.profiles.map((profile) => profile.childId),
          ),
        ],
      );
      await reopened.start();
      expect(reopened.controller.activeChildId, childB);
    },
  );
}

AdaptiveProgressState _adaptiveState(double mastery, String sessionId) =>
    AdaptiveProgressState(
      levelId: 'level-01',
      mastery: mastery,
      currentDifficulty: AdaptiveDifficulty.easy,
      completedSessionCount: 1,
      recentSessionScores: [mastery],
      masterySnapshots: const [],
      skillPerformance: const {},
      completedSessionIds: [sessionId],
      successfulMediumSessionCount: 0,
      completedLevelIds: const [],
      latestSessionId: sessionId,
    );

SessionResult _result(String sessionId) => SessionResult(
  sessionId: sessionId,
  levelId: 'level-01',
  startedAt: DateTime.utc(2026, 1, 2),
  completedAt: DateTime.utc(2026, 1, 2, 0, 1),
  evidence: const [],
);
