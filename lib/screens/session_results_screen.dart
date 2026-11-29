import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../domain/level_progression.dart';
import '../progress/level_progression_service.dart';
import '../progress/session_history_controller.dart';
import '../style/my_button.dart';
import '../style/palette.dart';
import '../style/responsive_screen.dart';

class SessionResultsScreen extends StatelessWidget {
  final Map<String, Object?>? sessionContext;
  const SessionResultsScreen({this.sessionContext, super.key});

  @override
  Widget build(BuildContext context) {
    final history = context.watch<SessionHistoryController>();
    final progression = context.watch<LevelProgressionService?>();
    final requestedId = sessionContext?['sessionId'];
    final result = requestedId is String
        ? history.results
              .where((item) => item.sessionId == requestedId)
              .firstOrNull
        : history.latestResult;
    final assessment = result == null
        ? null
        : history.learningStates
              .where(
                (state) =>
                    state.levelId == result.levelId &&
                    state.latestSessionId == result.sessionId,
              )
              .firstOrNull;
    final replay =
        result != null &&
        requestedId == result.sessionId &&
        sessionContext?['replay'] == true;
    final nextPlayable =
        result?.levelId == 'level-01' &&
        !replay &&
        assessment?.latestLevelComplete == true &&
        progression?.progress.statusOf('level-01') ==
            LevelProgressStatus.completed &&
        progression?.canLaunch('level-02') == true;
    final message = replay
        ? 'Harika! Bu seviyeyi tekrar tamamladın.'
        : assessment?.latestLevelComplete == true
        ? 'Harika! Seviyeyi tamamladın.'
        : 'Aferin! Pratik yapmaya devam edebilirsin.';
    return Scaffold(
      backgroundColor: Palette().backgroundPlaySession,
      body: ResponsiveScreen(
        squarishMainArea: Center(
          child: history.isLoading
              ? const CircularProgressIndicator()
              : history.errorMessage != null
              ? Text(history.errorMessage!)
              : result == null
              ? const Text('Henüz tamamlanmış bir oyun yok.')
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${result.correctCount} doğru cevap',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      message,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 22),
                    ),
                  ],
                ),
        ),
        rectangularMenuArea: MyButton(
          onPressed: () =>
              context.go(nextPlayable ? '/play/level-02' : '/levels'),
          child: Text(nextPlayable ? '2. seviyeye geç' : 'Seviyelere dön'),
        ),
      ),
    );
  }
}
