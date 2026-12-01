import 'dart:convert';
import 'package:adaptive_math_adventure/progress/child_data_gate.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:adaptive_math_adventure/app.dart';
import 'package:adaptive_math_adventure/family/family_module.dart';
import 'package:adaptive_math_adventure/persistence/adaptive_progress_repository.dart';
import 'package:adaptive_math_adventure/persistence/local_adaptive_progress_repository.dart';
import 'package:adaptive_math_adventure/persistence/local_session_result_persistence.dart';
import 'package:adaptive_math_adventure/persistence/session_result_persistence.dart';
import 'package:adaptive_math_adventure/progress/session_history_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:adaptive_math_adventure/family/data/key_value_store.dart';
import 'package:adaptive_math_adventure/persistence/local_screen_time_repository.dart';
import 'package:adaptive_math_adventure/screen_time/screen_time_controller.dart';
import 'package:adaptive_math_adventure/screen_time/screen_time_lifecycle_observer.dart';

void main() {
  test(
    'child time locks at limit and extra time survives reload per child',
    () async {
      final store = InMemoryKeyValueStore();
      final repository = LocalScreenTimeRepository(store: store);
      var now = DateTime(2026, 1, 2, 10);
      final child = ScreenTimeController(
        repository: repository,
        childId: 'one',
        clock: () => now,
        parentAuthorizer: () async => true,
      );
      await child.initialize();
      child.setChildAreaActive(true);
      expect(child.state.isTracking, isTrue);
      now = now.add(const Duration(minutes: 15));
      expect(child.canStartSession, isFalse);
      await child.stopTracking();
      expect(await child.grantExtraTime(const Duration(minutes: 5)), isTrue);
      expect(child.canStartSession, isTrue);
      await child.stopTracking();
      child.dispose();
      final reloaded = ScreenTimeController(
        repository: repository,
        childId: 'one',
        clock: () => now,
      );
      await reloaded.initialize();
      expect(reloaded.remainingTime, const Duration(minutes: 5));
      final other = ScreenTimeController(
        repository: repository,
        childId: 'two',
        clock: () => now,
      );
      await other.initialize();
      expect(other.remainingTime, const Duration(minutes: 15));
      reloaded.dispose();
      other.dispose();
    },
  );

  test('parent override is denied unless an authorizer approves', () async {
    final repository = LocalScreenTimeRepository(
      store: InMemoryKeyValueStore(),
    );
    final noAuthorizer = ScreenTimeController(
      repository: repository,
      childId: 'child',
    );
    await noAuthorizer.initialize();
    expect(
      await noAuthorizer.grantExtraTime(const Duration(minutes: 5)),
      isFalse,
    );
    expect(noAuthorizer.dailyLimit, const Duration(minutes: 15));

    var checks = 0;
    final rejected = ScreenTimeController(
      repository: repository,
      childId: 'child',
      parentAuthorizer: () async {
        checks++;
        return false;
      },
    );
    await rejected.initialize();
    expect(await rejected.grantExtraTime(const Duration(minutes: 5)), isFalse);
    expect(checks, 1);
    expect(rejected.dailyLimit, const Duration(minutes: 15));
    noAuthorizer.dispose();
    rejected.dispose();
  });

  test(
    'legacy global screen time is read per child without data loss',
    () async {
      final date = DateTime(2026, 1, 2);
      final legacy = <String, int>{
        'one:2026-01-02': 300,
        'extra:one:2026-01-02': 120,
        'two:2026-01-02': 900,
      };
      final store = InMemoryKeyValueStore({
        LocalScreenTimeRepository.storageKey: jsonEncode(legacy),
      });
      final repository = LocalScreenTimeRepository(store: store);
      expect(
        await repository.loadUsedTime('one', date),
        const Duration(minutes: 5),
      );
      expect(
        await repository.loadExtraTime('one', date),
        const Duration(minutes: 2),
      );
      expect(
        await repository.loadUsedTime('two', date),
        const Duration(minutes: 15),
      );

      await repository.saveUsedTime('one', date, const Duration(minutes: 6));
      final savedLegacy = await store.read(LocalScreenTimeRepository.storageKey);
      expect(
        jsonDecode(savedLegacy!),
        legacy,
      );
      expect(
        await repository.loadUsedTime('one', date),
        const Duration(minutes: 6),
      );
      expect(
        await repository.loadUsedTime('two', date),
        const Duration(minutes: 15),
      );
    },
  );
  testWidgets('locked child gets a fresh limit at local midnight', (
    tester,
  ) async {
    final store = InMemoryKeyValueStore();
    final repo = LocalScreenTimeRepository(store: store);
    var now = DateTime(2026, 1, 2, 23, 59, 59);
    await repo.saveUsedTime('child', now, const Duration(minutes: 20));
    await repo.saveExtraTime('child', now, const Duration(minutes: 5));
    final screen = ScreenTimeController(
      repository: repo,
      childId: 'child',
      clock: () => now,
    );
    await screen.initialize();
    screen.setChildAreaActive(true);
    expect(screen.canStartSession, isFalse);
    now = DateTime(2026, 1, 3);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(screen.canStartSession, isTrue);
    expect(screen.dailyLimit, const Duration(minutes: 15));
    expect(screen.state.isTracking, isTrue);
    screen.setChildAreaActive(false);
    await tester.pump();
    screen.dispose();
  });

  testWidgets('time crossing midnight is charged to the correct day', (
    tester,
  ) async {
    final repo = LocalScreenTimeRepository(store: InMemoryKeyValueStore());
    var now = DateTime(2026, 1, 2, 23, 59, 50);
    final screen = ScreenTimeController(
      repository: repo,
      childId: 'child',
      clock: () => now,
    );
    await screen.initialize();
    screen.setChildAreaActive(true);
    now = DateTime(2026, 1, 3, 0, 0, 5);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(screen.state.usedToday, const Duration(seconds: 5));
    expect(
      await repo.loadUsedTime('child', DateTime(2026, 1, 2)),
      const Duration(seconds: 10),
    );
    screen.setChildAreaActive(false);
    await tester.pump();
    expect(
      await repo.loadUsedTime('child', DateTime(2026, 1, 3)),
      const Duration(seconds: 5),
    );
    screen.dispose();
  });

  test('reset invalidates a queued screen time write', () async {
    final store = InMemoryKeyValueStore();
    final gate = ChildDataGate();
    final repository = LocalScreenTimeRepository(store: store, gate: gate);
    final entered = Completer<void>();
    final release = Completer<void>();
    final holding = gate.run(() async {
      entered.complete();
      await release.future;
    });
    await entered.future;
    final staleWrite = repository.saveUsedTime(
      'child',
      DateTime(2026, 1, 1),
      const Duration(minutes: 5),
    );
    final reset = gate.invalidateAndRun(() async {});
    release.complete();
    await Future.wait([holding, staleWrite, reset]);
    expect(
      await repository.loadUsedTime('child', DateTime(2026, 1, 1)),
      Duration.zero,
    );
  });

  testWidgets('paused lifecycle time is not charged', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final family = FamilyModule.local(
      preferences: InMemoryKeyValueStore(),
      secureStore: InMemoryKeyValueStore(),
    );
    await family.start();
    await family.controller.completeSetup(
      nickname: 'Test',
      age: 7,
      pin: '1234',
    );
    family.controller.enterChildMode();
    var now = DateTime(2026, 1, 2, 10);
    final screen = ScreenTimeController(
      repository: LocalScreenTimeRepository(store: InMemoryKeyValueStore()),
      childId: family.controller.profile!.childId,
      clock: () => now,
    );
    await screen.initialize();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ...family.providers,
          ChangeNotifierProvider<ScreenTimeController>.value(value: screen),
        ],
        child: const ScreenTimeLifecycleObserver(child: SizedBox.shrink()),
      ),
    );
    await tester.pump();
    expect(screen.state.isTracking, isTrue);

    now = now.add(const Duration(seconds: 10));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(screen.state.usedToday, const Duration(seconds: 10));

    now = now.add(const Duration(hours: 1));
    await tester.pump(const Duration(seconds: 5));
    expect(screen.state.usedToday, const Duration(seconds: 10));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(screen.state.isTracking, isTrue);
    now = now.add(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 1));
    expect(screen.state.usedToday, const Duration(seconds: 15));

    await tester.pumpWidget(const SizedBox.shrink());
    screen.dispose();
  });

  testWidgets('repeated lock checks keep a single tracking transition', (
    tester,
  ) async {
    var now = DateTime(2026, 1, 2, 10);
    final screen = ScreenTimeController(
      repository: LocalScreenTimeRepository(store: InMemoryKeyValueStore()),
      childId: 'child',
      clock: () => now,
    );
    await screen.initialize();
    final transitions = <bool>[];
    var previousTracking = false;
    screen.addListener(() {
      final isTracking = screen.state.isTracking;
      if (isTracking != previousTracking) {
        transitions.add(isTracking);
        previousTracking = isTracking;
      }
    });
    screen.setChildAreaActive(true);
    now = now.add(const Duration(minutes: 15));
    await tester.pump(const Duration(seconds: 1));
    expect(screen.state.isTracking, isFalse);
    for (var i = 0; i < 4; i++) {
      screen.setChildAreaActive(true);
      await tester.pump(const Duration(seconds: 1));
    }
    expect(screen.state.isTracking, isFalse);
    expect(screen.state.usedToday, const Duration(minutes: 15));
    expect(transitions, [true, false]);
    screen.setChildAreaActive(false);
    await tester.pump();
    screen.dispose();
  });

  testWidgets('child screen locks and parent can grant extra time', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = InMemoryKeyValueStore();
    final family = FamilyModule.local(
      preferences: store,
      secureStore: InMemoryKeyValueStore(),
    );
    await family.start();
    await family.controller.completeSetup(
      nickname: 'Test',
      age: 7,
      pin: '1234',
    );
    family.controller.enterChildMode();
    final repo = LocalScreenTimeRepository(store: store);
    var now = DateTime(2026, 1, 2, 10);
    final screen = ScreenTimeController(
      repository: repo,
      childId: family.controller.profile!.childId,
      clock: () => now,
      parentAuthorizer: () async => family.controller.isParentUnlocked,
    );
    await screen.initialize();
    final results = LocalSessionResultPersistence();
    final adaptive = LocalAdaptiveProgressRepository();
    final history = SessionHistoryController(results, adaptive);
    await history.load();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ...family.providers,
          ChangeNotifierProvider.value(value: screen),
          Provider<SessionResultPersistence>.value(value: results),
          Provider<AdaptiveProgressRepository>.value(value: adaptive),
          ChangeNotifierProvider.value(value: history),
        ],
        child: const AdaptiveMathAdventureApp(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(screen.state.isTracking, isTrue);
    now = now.add(const Duration(minutes: 15));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(
      find.text('G\u00fcnl\u00fck oyun s\u00fcren doldu.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Ebeveyne d\u00f6n'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('role-parent')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('role-parent')));
    await tester.pump(const Duration(seconds: 1));
    for (final digit in ['1', '2', '3', '4']) {
      await tester.tap(find.byKey(ValueKey('pin-key-$digit')));
      await tester.pump(const Duration(milliseconds: 300));
    }
    await tester.pump(const Duration(seconds: 1));
    final tab = find.text('Ekran S\u00fcresi');
    await tester.ensureVisible(tab);
    await tester.tap(tab);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await tester.tap(find.byKey(const ValueKey('grant-extra-time')));
    await tester.pump(const Duration(seconds: 1));
    expect(screen.canStartSession, isTrue);
    expect(screen.remainingTime, const Duration(minutes: 5));
    await tester.pumpWidget(const SizedBox.shrink());
    screen.dispose();
  });
}
