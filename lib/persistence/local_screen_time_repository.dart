import 'dart:convert';

import '../family/data/key_value_store.dart';
import 'screen_time_repository.dart';

class LocalScreenTimeRepository implements ScreenTimeRepository {
  static const String storageKey =
      'adaptiveMathAdventure.screenTime.v1';

  final KeyValueStore _store;

  LocalScreenTimeRepository({required this._store});

  String _dateKey(String childId, DateTime date) {
    final year = date.year;
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');

    return '$childId:$year-$month-$day';
  }

  Future<Map<String, dynamic>> _readData() async {
    final raw = await _store.read(storageKey);

    if (raw == null || raw.isEmpty) {
      return {};
    }

    final decoded = jsonDecode(raw);

    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid screen time data.');
    }

    return decoded;
  }

  @override
  Future<Duration> loadUsedTime(String childId, DateTime date) async {
    final data = await _readData();
    final seconds = data[_dateKey(childId, date)];

    if (seconds is! int || seconds < 0) {
      return Duration.zero;
    }

    return Duration(seconds: seconds);
  }

  @override
  Future<void> saveUsedTime(
    String childId,
    DateTime date,
    Duration usedTime,
  ) async {
    final data = await _readData();
    data[_dateKey(childId, date)] = usedTime.inSeconds;

    await _store.write(storageKey, jsonEncode(data));
  }
}
