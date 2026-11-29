import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../domain/level_progression.dart';
import 'level_progress_repository.dart';

class LocalLevelProgressRepository implements LevelProgressRepository {
  final Future<SharedPreferences> _preferences;
  LocalLevelProgressRepository({Future<SharedPreferences>? preferences})
    : _preferences = preferences ?? SharedPreferences.getInstance();
  String _key(String childId) =>
      'adaptiveMathAdventure.levelProgress.v1.${base64Url.encode(utf8.encode(childId))}';

  @override
  Future<LevelProgress?> load(String childId) async {
    final data = (await _preferences).getString(_key(childId));
    if (data == null) return null;
    final json = jsonDecode(data) as Map<String, dynamic>;
    final levels = Map<String, dynamic>.from(json['levels'] as Map);
    return LevelProgress(
      levels: {
        for (final entry in levels.entries)
          entry.key: LevelProgressStatus.values.byName(entry.value as String),
      },
      processedSessionIds: Set<String>.from(
        json['processedSessionIds'] as List,
      ),
    );
  }

  @override
  Future<void> save(String childId, LevelProgress progress) async {
    final saved = await (await _preferences).setString(
      _key(childId),
      jsonEncode({
        'levels': {
          for (final entry in progress.levels.entries)
            entry.key: entry.value.name,
        },
        'processedSessionIds': progress.processedSessionIds.toList(),
      }),
    );
    if (!saved) throw StateError('Level progress could not be saved.');
  }
}
