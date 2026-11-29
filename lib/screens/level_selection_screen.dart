import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../domain/level_progression.dart';
import '../progress/level_progression_service.dart';
import '../progress/child_data_gate.dart';
import '../persistence/adaptive_progress_repository.dart';
import '../persistence/session_result_persistence.dart';

import '../content/level_catalog.dart';
import '../style/my_button.dart';
import '../style/palette.dart';
import '../style/responsive_screen.dart';

class LevelSelectionScreen extends StatelessWidget {
  final bool showUnavailableMessage;

  const LevelSelectionScreen({this.showUnavailableMessage = false, super.key});

  @override
  Widget build(BuildContext context) {
    final palette = Palette();
    final progression = context.watch<LevelProgressionService?>();
    return Scaffold(
      backgroundColor: palette.backgroundLevelSelection,
      body: ResponsiveScreen(
        topMessageArea: progression?.error != null
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(progression!.error!),
                  TextButton(
                    onPressed: () async {
                      try {
                        final adaptive = context
                            .read<AdaptiveProgressRepository>();
                        final results = context
                            .read<SessionResultPersistence>();
                        final gate = context.read<ChildDataGate?>();
                        final generation = gate?.generation;
                        if (gate == null) {
                          await progression.recover(adaptive, results: results);
                        } else {
                          await gate.run(() async {
                            if (generation != gate.generation) {
                              throw StateError(
                                'Recovery invalidated by reset.',
                              );
                            }
                            await progression.recover(
                              adaptive,
                              results: results,
                            );
                          });
                        }
                        progression.reportError(null);
                      } catch (error) {
                        progression.reportError(
                          'Could not recover level progress: $error',
                        );
                      }
                    },
                    child: const Text('Retry saving progress'),
                  ),
                ],
              )
            : showUnavailableMessage
            ? const Text(
                'That level is unknown, locked, or not available yet.',
                textAlign: TextAlign.center,
              )
            : const SizedBox.shrink(),
        squarishMainArea: Column(
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Choose a level',
                style: TextStyle(fontSize: 30, fontWeight: FontWeight.bold),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: LevelCatalog.all.length,
                itemBuilder: (context, index) {
                  final level = LevelCatalog.all[index];
                  final status =
                      progression?.progress.statusOf(level.id) ??
                      (level.number == 1
                          ? LevelProgressStatus.available
                          : LevelProgressStatus.locked);
                  final canLaunch =
                      progression?.canLaunch(level.id) ??
                      LevelCatalog.canLaunch(level.id);
                  final unlocked = status != LevelProgressStatus.locked;
                  return ListTile(
                    key: ValueKey('level-${level.number}'),
                    enabled: canLaunch,
                    leading: CircleAvatar(child: Text(level.number.toString())),
                    title: Text(
                      'Level ${level.number}: ${level.learningTopic}',
                    ),
                    subtitle: Text(
                      !unlocked
                          ? 'Locked'
                          : !level.isImplemented
                          ? 'Unlocked - playable content pending'
                          : status == LevelProgressStatus.completed
                          ? 'Completed - replay available'
                          : status == LevelProgressStatus.inProgress
                          ? 'In progress'
                          : level.learningObjective,
                    ),
                    trailing: Icon(
                      canLaunch
                          ? Icons.play_arrow
                          : unlocked
                          ? Icons.lock_open
                          : Icons.lock_outline,
                    ),
                    onTap: canLaunch
                        ? () => context.go('/play/${level.id}')
                        : null,
                  );
                },
              ),
            ),
          ],
        ),
        rectangularMenuArea: MyButton(
          onPressed: () => context.go('/'),
          child: const Text('Back'),
        ),
      ),
    );
  }
}
