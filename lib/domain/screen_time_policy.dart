class ScreenTimePolicy {
  static const Duration dailyLimit = Duration(minutes: 15);

  bool canStartSession(Duration usedToday) {
    return usedToday < dailyLimit;
  }

  Duration remainingTime(Duration usedToday) {
    final remaining = dailyLimit - usedToday;

    if (remaining.isNegative) {
      return Duration.zero;
    }

    return remaining;
  }
}
