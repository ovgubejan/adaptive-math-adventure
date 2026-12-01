import 'dart:async';

import 'package:flutter/foundation.dart';

import '../domain/screen_time_policy.dart';
import '../domain/screen_time_state.dart';
import '../persistence/screen_time_repository.dart';

typedef ParentAuthorizer = Future<bool> Function();

class ScreenTimeController extends ChangeNotifier {
  final ScreenTimeRepository _repository;
  final ParentAuthorizer? _parentAuthorizer;
  final String childId;
  final DateTime Function() _clock;

  Duration _usedToday = Duration.zero;
  Duration _extraToday = Duration.zero;
  DateTime? _startedAt;
  DateTime? _trackingDate;
  DateTime? _loadedDate;
  Future<void>? _dayChange;
  Timer? _timer;
  bool _isTracking = false;
  bool _isInitialized = false;
  bool _isChildAreaActive = false;

  factory ScreenTimeController({
    required ScreenTimeRepository repository,
    required String childId,
    DateTime Function()? clock,
    ParentAuthorizer? parentAuthorizer,
  }) => ScreenTimeController._(repository, childId, clock, parentAuthorizer);

  ScreenTimeController._(
    this._repository,
    this.childId,
    DateTime Function()? clock,
    this._parentAuthorizer,
  ) : _clock = clock ?? DateTime.now;

  ScreenTimeState get state =>
      ScreenTimeState(usedToday: _currentUsedTime, isTracking: _isTracking);

  Duration get _currentUsedTime {
    if (!_isTracking || _startedAt == null) {
      return _usedToday;
    }

    return _usedToday + _clock().difference(_startedAt!);
  }

  Duration get dailyLimit => ScreenTimePolicy.dailyLimit + _extraToday;

  Duration get remainingTime => dailyLimit > _currentUsedTime
      ? dailyLimit - _currentUsedTime
      : Duration.zero;

  bool get canStartSession => _isInitialized && _currentUsedTime < dailyLimit;

  Future<void> initialize() async {
    final now = _clock();
    _loadedDate = _dateOf(now);
    _usedToday = await _repository.loadUsedTime(childId, now);
    _extraToday = await _repository.loadExtraTime(childId, now);
    _isInitialized = true;
    notifyListeners();

    if (_isChildAreaActive) {
      await startTracking();
    }
  }

  static DateTime _dateOf(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  void setChildAreaActive(bool isActive) {
    _isChildAreaActive = isActive;
    if (isActive) {
      // Keep watching the date even after the daily limit has been reached.
      _timer ??= Timer.periodic(const Duration(seconds: 1), (_) async {
        await _syncDay();
        if (!_isChildAreaActive) return;
        if (_isTracking && !canStartSession) {
          await stopTracking();
        } else if (!_isTracking && canStartSession) {
          await startTracking();
        } else {
          notifyListeners();
        }
      });
      startTracking();
    } else {
      _timer?.cancel();
      _timer = null;
      stopTracking();
    }
  }

  Future<void> _syncDay() async {
    if (!_isInitialized || _loadedDate == _dateOf(_clock())) return;
    final pending = _dayChange;
    if (pending != null) {
      await pending;
      return;
    }
    final change = _changeDay();
    _dayChange = change;
    try {
      await change;
    } finally {
      _dayChange = null;
    }
  }

  Future<void> _changeDay() async {
    final now = _clock();
    final newDate = _dateOf(now);
    final oldDate = _loadedDate!;
    final wasTracking = _isTracking;
    if (wasTracking) {
      // Attribute time before local midnight to the previous day only.
      final boundary = newDate.isAfter(oldDate)
          ? DateTime(oldDate.year, oldDate.month, oldDate.day + 1)
          : now;
      final elapsed = boundary.difference(_startedAt!);
      if (!elapsed.isNegative) _usedToday += elapsed;
      if (_usedToday > dailyLimit) _usedToday = dailyLimit;
      _isTracking = false;
      _startedAt = null;
      _trackingDate = null;
      await _repository.saveUsedTime(childId, oldDate, _usedToday);
    }
    _usedToday = await _repository.loadUsedTime(childId, newDate);
    _extraToday = await _repository.loadExtraTime(childId, newDate);
    _loadedDate = newDate;
    if (wasTracking && _isChildAreaActive) {
      _startedAt = newDate.isAfter(oldDate) ? newDate : now;
      _trackingDate = newDate;
      _isTracking = true;
    } else if (wasTracking && newDate.isAfter(oldDate)) {
      _usedToday += now.difference(newDate);
      if (_usedToday > dailyLimit) _usedToday = dailyLimit;
      await _repository.saveUsedTime(childId, newDate, _usedToday);
    }
    notifyListeners();
  }

  Future<void> startTracking() async {
    if (!_isInitialized || !_isChildAreaActive) return;
    if (_loadedDate != _dateOf(_clock())) await _syncDay();
    if (!_isChildAreaActive || _isTracking || !canStartSession) return;
    _startedAt = _clock();
    _trackingDate = _dateOf(_startedAt!);
    _isTracking = true;
    notifyListeners();
  }

  Future<void> stopTracking() async {
    if (!_isTracking || _startedAt == null) return;
    await _syncDay();
    if (!_isTracking || _startedAt == null) return;
    final elapsed = _clock().difference(_startedAt!);
    if (!elapsed.isNegative) _usedToday += elapsed;
    if (_usedToday > dailyLimit) _usedToday = dailyLimit;
    _isTracking = false;
    _startedAt = null;
    final trackingDate = _trackingDate!;
    _trackingDate = null;
    await _repository.saveUsedTime(childId, trackingDate, _usedToday);
    notifyListeners();
  }

  Future<bool> grantExtraTime(Duration amount) async {
    if (amount <= Duration.zero) return false;
    final authorize = _parentAuthorizer;
    if (authorize == null) return false;
    try {
      if (!await authorize()) return false;
    } catch (_) {
      return false;
    }
    await _syncDay();
    final updated = _extraToday + amount;
    await _repository.saveExtraTime(childId, _clock(), updated);
    _extraToday = updated;
    notifyListeners();
    if (_isChildAreaActive) await startTracking();
    return true;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
