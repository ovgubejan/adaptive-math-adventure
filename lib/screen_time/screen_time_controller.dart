import 'dart:async';

import 'package:flutter/foundation.dart';

import '../domain/screen_time_policy.dart';
import '../domain/screen_time_state.dart';
import '../persistence/screen_time_repository.dart';

class ScreenTimeController extends ChangeNotifier {
  final ScreenTimeRepository _repository;
  final String childId;
  final DateTime Function() _clock;

  Duration _usedToday = Duration.zero;
  Duration _extraToday = Duration.zero;
  DateTime? _startedAt;
  DateTime? _trackingDate;
  Timer? _timer;
  bool _isTracking = false;
  bool _isInitialized = false;
  bool _isChildAreaActive = false;

  ScreenTimeController({
    required ScreenTimeRepository repository,
    required this.childId,
    DateTime Function()? clock,
  }) : _repository = repository,
       _clock = clock ?? DateTime.now;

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
    _usedToday = await _repository.loadUsedTime(childId, now);
    _extraToday = await _repository.loadExtraTime(childId, now);
    _isInitialized = true;
    notifyListeners();

    if (_isChildAreaActive) {
      await startTracking();
    }
  }

  void setChildAreaActive(bool isActive) {
    _isChildAreaActive = isActive;

    if (isActive) {
      startTracking();
    } else {
      stopTracking();
    }
  }

  Future<void> startTracking() async {
    if (!_isInitialized ||
        !_isChildAreaActive ||
        _isTracking ||
        !canStartSession) {
      return;
    }

    _startedAt = _clock();
    _trackingDate = DateTime(
      _startedAt!.year,
      _startedAt!.month,
      _startedAt!.day,
    );
    _isTracking = true;

    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!canStartSession) {
        stopTracking();
      } else {
        notifyListeners();
      }
    });

    notifyListeners();
  }

  Future<void> stopTracking() async {
    if (!_isTracking || _startedAt == null) {
      return;
    }

    final elapsed = _clock().difference(_startedAt!);
    _usedToday += elapsed;

    if (_usedToday > dailyLimit) {
      _usedToday = dailyLimit;
    }

    _isTracking = false;
    _startedAt = null;
    _timer?.cancel();
    _timer = null;

    final trackingDate = _trackingDate!;
    _trackingDate = null;

    await _repository.saveUsedTime(childId, trackingDate, _usedToday);

    notifyListeners();
  }

  Future<void> grantExtraTime(Duration amount) async {
    if (amount <= Duration.zero) return;
    final updated = _extraToday + amount;
    await _repository.saveExtraTime(childId, _clock(), updated);
    _extraToday = updated;
    notifyListeners();
    if (_isChildAreaActive) await startTracking();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
