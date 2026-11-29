import '../domain/activity_content.dart';
import '../domain/activity_type.dart';
import '../domain/math_question.dart';
import 'matching_content.dart';

void validateActivityQuestion(MathQuestion question) {
  if (question.activityType == ActivityType.matching) {
    MatchingContent.fromQuestion(question);
  } else {
    ActivityContent.fromQuestion(question);
  }
}
