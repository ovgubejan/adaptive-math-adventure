import '../domain/level_progression.dart';

abstract class LevelProgressRepository {
  Future<LevelProgress?> load(String childId);
  Future<void> save(String childId, LevelProgress progress);
}
