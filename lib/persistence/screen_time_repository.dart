abstract class ScreenTimeRepository {
  Future<Duration> loadUsedTime(String childId, DateTime date);

  Future<Duration> loadExtraTime(String childId, DateTime date);

  Future<void> saveExtraTime(String childId, DateTime date, Duration extraTime);

  Future<void> saveUsedTime(String childId, DateTime date, Duration usedTime);
}
