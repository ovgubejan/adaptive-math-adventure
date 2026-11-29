class ScreenTimeState {
  final Duration usedToday;
  final bool isTracking;

  const ScreenTimeState({
    this.usedToday = Duration.zero,
    this.isTracking = false,
  });
}
