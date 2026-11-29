import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'app.dart';
import 'persistence/adaptive_progress_repository.dart';
import 'persistence/local_adaptive_progress_repository.dart';
import 'persistence/local_session_result_persistence.dart';
import 'persistence/session_result_persistence.dart';
import 'progress/session_history_controller.dart';
import 'progress/level_progression_service.dart';
import 'persistence/local_level_progress_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final persistence = LocalSessionResultPersistence();
  final adaptiveProgress = LocalAdaptiveProgressRepository();
  // Stable prototype identity until the family module supplies a real ID.
  final progression = LevelProgressionService(
    childId: 'temporary-child',
    allowUnscopedRecovery: true,
    repository: LocalLevelProgressRepository(),
  );
  await progression.load();
  try {
    await progression.recover(adaptiveProgress, results: persistence);
  } catch (error) {
    progression.error = 'Could not recover level progress: $error';
  }
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<LevelProgressionService>.value(
          value: progression,
        ),
        Provider<SessionResultPersistence>.value(value: persistence),
        Provider<AdaptiveProgressRepository>.value(value: adaptiveProgress),
        ChangeNotifierProvider(
          create: (_) =>
              SessionHistoryController(persistence, adaptiveProgress)..load(),
        ),
      ],
      child: const AdaptiveMathAdventureApp(),
    ),
  );
}
