import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'app.dart';
import 'family/family_module.dart';
import 'family/data/key_value_store.dart';
import 'persistence/adaptive_progress_repository.dart';
import 'persistence/local_adaptive_progress_repository.dart';
import 'persistence/local_screen_time_repository.dart';
import 'persistence/local_session_result_persistence.dart';
import 'persistence/screen_time_repository.dart';
import 'persistence/session_result_persistence.dart';
import 'progress/session_history_controller.dart';
import 'screen_time/screen_time_controller.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  final persistence = LocalSessionResultPersistence();
  final adaptiveProgress = LocalAdaptiveProgressRepository();

  final preferences = SharedPreferencesKeyValueStore();
  final family = FamilyModule.local(preferences: preferences)..start();

  final screenTimeRepository =
      LocalScreenTimeRepository(store: preferences);

  runApp(
    MultiProvider(
      providers: [
        Provider<SessionResultPersistence>.value(value: persistence),
        Provider<AdaptiveProgressRepository>.value(value: adaptiveProgress),
        Provider<ScreenTimeRepository>.value(value: screenTimeRepository),
        ChangeNotifierProvider(
          create: (_) =>
              SessionHistoryController(persistence, adaptiveProgress)..load(),
        ),
        ChangeNotifierProvider(
          create: (_) => ScreenTimeController(
            repository: screenTimeRepository,
            childId: 'default-child',
          )..initialize(),
        ),
        ...family.providers,
      ],
      child: const AdaptiveMathAdventureApp(),
    ),
  );
}
