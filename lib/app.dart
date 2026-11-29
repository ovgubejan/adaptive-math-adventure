import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'family/application/family_controller.dart';
import 'screen_time/screen_time_controller.dart';

import 'family/navigation/family_navigation.dart';
import 'navigation/app_router.dart';
import 'screen_time/screen_time_lifecycle_observer.dart';
import 'style/palette.dart';

class AdaptiveMathAdventureApp extends StatelessWidget {
  const AdaptiveMathAdventureApp({super.key});

  @override
  Widget build(BuildContext context) {
    final palette = Palette();

    return ScreenTimeLifecycleObserver(
      child: MaterialApp.router(
        title: 'Adaptive Math Adventure',
        theme:
            ThemeData.from(
              colorScheme: ColorScheme.fromSeed(
                seedColor: palette.darkPen,
                surface: palette.backgroundMain,
              ),
              textTheme: TextTheme(bodyMedium: TextStyle(color: palette.ink)),
              useMaterial3: true,
            ).copyWith(
              scaffoldBackgroundColor: palette.backgroundMain,
              filledButtonTheme: FilledButtonThemeData(
                style: FilledButton.styleFrom(
                  textStyle: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
        builder: (context, child) {
          final family = context.watch<FamilyController?>();
          final screenTime = context.watch<ScreenTimeController?>();
          if (family?.role != FamilyRole.child ||
              screenTime == null ||
              screenTime.canStartSession) {
            return child!;
          }
          return Stack(
            children: [
              child!,
              Material(
                color: Colors.white,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Günlük oyun süren doldu.'),
                      FilledButton(
                        onPressed: () {
                          family!.returnToRolePicker();
                        },
                        child: const Text('Ebeveyne dön'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
        routerConfig: createAppRouter(
          family: FamilyNavigation.maybeOf(context),
        ),
      ),
    );
  }
}
