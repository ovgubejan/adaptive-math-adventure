abstract class ScreenTimeRepository {
  Future<Duration> loadUsedTime(String childId, DateTime date);

  Future<void> saveUsedTime(
    String childId,
    DateTime date,
    Duration usedTime,
  );
}
