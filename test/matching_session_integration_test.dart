import 'package:adaptive_math_adventure/content/level_catalog.dart';
import 'package:adaptive_math_adventure/content/question_repository.dart';
import 'package:adaptive_math_adventure/domain/activity_type.dart';
import 'package:adaptive_math_adventure/domain/adaptive_assessment.dart';
import 'package:adaptive_math_adventure/mechanics/activity_renderer.dart';
import 'package:adaptive_math_adventure/persistence/local_level_progress_repository.dart';
import 'package:adaptive_math_adventure/persistence/local_session_result_persistence.dart';
import 'package:adaptive_math_adventure/presentation/counting_theme.dart';
import 'package:adaptive_math_adventure/progress/level_progression_service.dart';
import 'package:adaptive_math_adventure/session/adaptive_session_planner.dart';
import 'package:adaptive_math_adventure/session/session_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'unlocked level two plans and completes matching through renderer',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final progression = LevelProgressionService(
        childId: 'child',
        repository: LocalLevelProgressRepository(),
      );
      await progression.load();
      expect(progression.canLaunch('level-02'), isFalse);
      await progression.start('level-01');
      await progression.finish(
        levelId: 'level-01',
        sessionId: 'qualifying',
        levelComplete: true,
      );
      expect(progression.canLaunch('level-02'), isTrue);
      final level = LevelCatalog.byId('level-02')!;
      final bank = QuestionRepository().questionsFor(level);
      final planner = AdaptiveSessionPlanner();
      final plan =
          List.generate(
            50,
            (seed) => planner.plan(
              level: level,
              questionBank: bank,
              previousMastery: 0,
              recommendedDifficulty: AdaptiveDifficulty.easy,
              focusSkill: null,
              recentQuestionIds: const [],
              randomSeed: seed,
            ),
          ).firstWhere(
            (p) =>
                p.questions.any((q) => q.activityType == ActivityType.matching),
          );
      expect(plan.questions.length, 5);
      final controller = SessionController(
        questionRepository: QuestionRepository(),
        persistence: LocalSessionResultPersistence(),
        progression: progression,
      );
      await controller.startPlannedSession(level.id, plan.questions);
      var rendered = false;
      while (controller.status == SessionStatus.active) {
        final question = controller.currentQuestion!;
        if (question.activityType == ActivityType.matching) {
          rendered = true;
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: ActivityRenderer(
                    question: question,
                    theme: CountingTheme.themes.first,
                    onAnswer: controller.submitAnswer,
                  ),
                ),
              ),
            ),
          );
          await tester.tap(
            find.byKey(const ValueKey('matching-left-number_2')),
          );
          await tester.pump();
          await tester.tap(
            find.byKey(const ValueKey('matching-right-apples_2')),
          );
          await tester.pump();
          await tester.tap(
            find.byKey(const ValueKey('matching-left-number_3')),
          );
          await tester.pump();
          await tester.tap(
            find.byKey(const ValueKey('matching-right-bananas_3')),
          );
          await tester.pump();
          await tester.tap(find.byKey(const ValueKey('matching-submit')));
          await tester.pump();
          expect(controller.lastAnswerCorrect, isTrue);
        } else {
          controller.submitAnswer(question.correctAnswer);
        }
        await controller.advance();
      }
      expect(rendered, isTrue);
      expect(controller.result!.correctCount, 5);
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    },
  );

  testWidgets('incorrect Match Pairs answer is recorded in the session', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final progression = LevelProgressionService(
      childId: 'incorrect-match',
      repository: LocalLevelProgressRepository(),
    );
    await progression.load();
    await progression.finish(
      levelId: 'level-01',
      sessionId: 'qualifying',
      levelComplete: true,
    );
    final level = LevelCatalog.byId('level-02')!;
    final bank = QuestionRepository().questionsFor(level);
    final planner = AdaptiveSessionPlanner();
    final plan =
        List.generate(
          50,
          (seed) => planner.plan(
            level: level,
            questionBank: bank,
            previousMastery: 0,
            recommendedDifficulty: AdaptiveDifficulty.easy,
            focusSkill: null,
            recentQuestionIds: const [],
            randomSeed: seed,
          ),
        ).firstWhere(
          (candidate) => candidate.questions.any(
            (q) => q.activityType == ActivityType.matching,
          ),
        );
    final matchingQuestion = plan.questions.firstWhere(
      (q) => q.activityType == ActivityType.matching,
    );
    final controller = SessionController(
      questionRepository: QuestionRepository(),
      persistence: LocalSessionResultPersistence(),
      progression: progression,
    );
    await controller.startPlannedSession(level.id, plan.questions);

    while (controller.status == SessionStatus.active) {
      final question = controller.currentQuestion!;
      if (question.id == matchingQuestion.id) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: ActivityRenderer(
                  question: question,
                  theme: CountingTheme.themes.first,
                  onAnswer: controller.submitAnswer,
                ),
              ),
            ),
          ),
        );
        for (final pair in const [
          ['number_2', 'bananas_3'],
          ['number_3', 'apples_2'],
        ]) {
          await tester.tap(find.byKey(ValueKey('matching-left-${pair[0]}')));
          await tester.pump();
          await tester.tap(find.byKey(ValueKey('matching-right-${pair[1]}')));
          await tester.pump();
        }
        await tester.tap(find.byKey(const ValueKey('matching-submit')));
        await tester.pump();
        expect(controller.lastAnswerCorrect, isFalse);
      } else {
        controller.submitAnswer(question.correctAnswer);
      }
      await controller.advance();
    }

    final result = controller.result!;
    expect(result.correctCount, 4);
    final submittedEvidence = result.evidence.singleWhere(
      (item) => item.questionId == matchingQuestion.id,
    );
    expect(submittedEvidence.attempts.single.isCorrect, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });
}
