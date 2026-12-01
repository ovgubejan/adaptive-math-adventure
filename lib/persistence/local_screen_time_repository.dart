import 'dart:convert';

import '../family/data/key_value_store.dart';
import '../progress/child_data_gate.dart';
import 'screen_time_repository.dart';

class LocalScreenTimeRepository implements ScreenTimeRepository {
  static const String storageKey = 'adaptiveMathAdventure.screenTime.v1';

  final KeyValueStore _store;
  final ChildDataGate? gate;
  final int? generation;

  factory LocalScreenTimeRepository({
    required KeyValueStore store,
    ChildDataGate? gate,
  }) => LocalScreenTimeRepository._(store, gate: gate);

  LocalScreenTimeRepository._(this._store, {this.gate})
    : generation = gate?.generation;

  String _storageKey(String childId) =>
      '$storageKey.${base64Url.encode(utf8.encode(childId))}';

  String _dateKey(String childId, DateTime date) {
    final year = date.year;
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');

    return '$childId:$year-$month-$day';
  }

  Future<Map<String, dynamic>> _readData(String childId) async {
    final scopedRaw = await _store.read(_storageKey(childId));
    if (scopedRaw != null && scopedRaw.isNotEmpty) {
      return _decode(scopedRaw);
    }

    // Older versions kept every child's dates under one global key. Read only
    // this child's entries and leave the legacy value intact as a safe backup.
    final legacyRaw = await _store.read(storageKey);
    if (legacyRaw == null || legacyRaw.isEmpty) return {};
    Map<String, dynamic> legacy;
    try {
      legacy = _decode(legacyRaw);
    } on FormatException {
      return {};
    }
    final childPrefix = '$childId:';
    final extraPrefix = 'extra:$childPrefix';
    return {
      for (final entry in legacy.entries)
        if (entry.key.startsWith(childPrefix) ||
            entry.key.startsWith(extraPrefix))
          entry.key: entry.value,
    };
  }

  Map<String, dynamic> _decode(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const FormatException('Invalid screen time data.');
    }
    return Map<String, dynamic>.from(decoded);
  }

  @override
  Future<Duration> loadUsedTime(String childId, DateTime date) async {
    final data = await _readData(childId);
    final seconds = data[_dateKey(childId, date)];

    if (seconds is! int || seconds < 0) {
      return Duration.zero;
    }

    return Duration(seconds: seconds);
  }

  @override
  Future<Duration> loadExtraTime(String childId, DateTime date) async {
    final data = await _readData(childId);
    final seconds = data['extra:${_dateKey(childId, date)}'];
    return Duration(seconds: seconds is int && seconds > 0 ? seconds : 0);
  }

  @override
  Future<void> saveExtraTime(
    String childId,
    DateTime date,
    Duration extraTime,
  ) async {
    await _write(
      childId,
      'extra:${_dateKey(childId, date)}',
      extraTime.inSeconds,
    );
  }

  @override
  Future<void> saveUsedTime(
    String childId,
    DateTime date,
    Duration usedTime,
  ) async {
    await _write(childId, _dateKey(childId, date), usedTime.inSeconds);
  }

  Future<void> _write(String childId, String key, int value) async {
    Future<void> write() async {
      if (gate != null && generation != gate!.generation) return;
      final data = await _readData(childId);
      data[key] = value;
      await _store.write(_storageKey(childId), jsonEncode(data));
    }

    if (gate == null) {
      await write();
    } else {
      await gate!.run(write);
    }
  }
}
