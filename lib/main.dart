import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'app.dart';
import 'family/family_module.dart';
import 'family/data/child_data_module.dart';
import 'family/data/key_value_store.dart';
import 'progress/child_data_gate.dart';
import 'persistence/adaptive_progress_repository.dart';
import 'persistence/local_adaptive_progress_repository.dart';
import 'persistence/local_session_result_persistence.dart';
import 'persistence/session_result_persistence.dart';
import 'progress/session_history_controller.dart';
import 'progress/level_progression_service.dart';
import 'persistence/local_level_progress_repository.dart';
import 'persistence/local_screen_time_repository.dart';
import 'screen_time/screen_time_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final gate = ChildDataGate();
  final store = SharedPreferencesKeyValueStore();
  late final FamilyModule family;
  family = FamilyModule.local(
    preferences: store,
    dataGate: gate,
    childDataModules: [
      ActiveChildDataModule(
        store,
        () => family.controller.activeChildId,
        childIds: () =>
            family.controller.profiles.map((profile) => profile.childId),
      ),
    ],
  );
  await family.start();
  runApp(
    MultiProvider(
      providers: [
        ...family.providers,
        Provider<ChildDataGate>.value(value: gate),
      ],
      child: _FamilyRuntime(family: family),
    ),
  );
}

class _FamilyRuntime extends StatefulWidget {
  final FamilyModule family;
  const _FamilyRuntime({required this.family});
  @override
  State<_FamilyRuntime> createState() => _FamilyRuntimeState();
}

class _FamilyRuntimeState extends State<_FamilyRuntime> {
  String? _id;
  int? _generation;
  late SessionResultPersistence _results;
  late AdaptiveProgressRepository _adaptive;
  late LevelProgressionService _progression;
  late SessionHistoryController _history;
  late ScreenTimeController _screenTime;
  late Future<void> _ready;

  void _bind(String id) {
    if (_id != null) {
      final previousScreenTime = _screenTime;
      final previousHistory = _history;
      final previousProgression = _progression;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        previousScreenTime.setChildAreaActive(false);
        await previousScreenTime.stopTracking();
        previousScreenTime.dispose();
        previousHistory.dispose();
        previousProgression.dispose();
      });
    }
    _id = id;
    _generation = context.read<ChildDataGate>().generation;
    _results = LocalSessionResultPersistence(childId: id);
    _adaptive = LocalAdaptiveProgressRepository(childId: id);
    _progression = LevelProgressionService(
      childId: id,
      repository: LocalLevelProgressRepository(),
      allowUnscopedRecovery: true,
    );
    _history = SessionHistoryController(_results, _adaptive);
    _screenTime = ScreenTimeController(
      repository: LocalScreenTimeRepository(
        store: SharedPreferencesKeyValueStore(),
        gate: context.read<ChildDataGate>(),
      ),
      childId: id,
      parentAuthorizer: () async =>
          widget.family.controller.isParentUnlocked &&
          widget.family.controller.profile?.childId == id,
    );
    _ready = _load(_progression, _adaptive, _results, _history, _screenTime);
  }

  Future<void> _load(
    LevelProgressionService progression,
    AdaptiveProgressRepository adaptive,
    SessionResultPersistence results,
    SessionHistoryController history,
    ScreenTimeController screenTime,
  ) async {
    final gate = context.read<ChildDataGate>();
    final generation = gate.generation;
    await gate.run(() async {
      if (generation != gate.generation) return;
      await progression.load();
      await progression.recover(adaptive, results: results);
      await history.load();
      await screenTime.initialize();
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.family.controller,
    builder: (context, _) {
      final id = widget.family.controller.activeChildId ?? 'no-profile';
      if (_id != id ||
          _generation != context.read<ChildDataGate>().generation) {
        _bind(id);
      }
      return FutureBuilder<void>(
        future: _ready,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const MaterialApp(
              home: Scaffold(body: Center(child: CircularProgressIndicator())),
            );
          }
          if (snapshot.hasError) {
            return MaterialApp(
              home: Scaffold(
                body: Text('Could not load child data: ${snapshot.error}'),
              ),
            );
          }
          return MultiProvider(
            providers: [
              ChangeNotifierProvider<ScreenTimeController>.value(
                value: _screenTime,
              ),
              Provider<SessionResultPersistence>.value(value: _results),
              Provider<AdaptiveProgressRepository>.value(value: _adaptive),
              ChangeNotifierProvider<LevelProgressionService>.value(
                value: _progression,
              ),
              ChangeNotifierProvider<SessionHistoryController>.value(
                value: _history,
              ),
            ],
            child: const AdaptiveMathAdventureApp(),
          );
        },
      );
    },
  );
}
