import 'dart:convert';
import 'dart:math';

import '../domain/child_profile.dart';
import '../domain/consent_record.dart';
import '../domain/trash_entry.dart';
import '../family_config.dart';
import 'family_repositories.dart';
import 'key_value_store.dart';
import 'pin_hasher.dart';

/// Depo arayüzlerinin cihazda çalışan (yerel) uygulamaları.
///
/// Sunucu desteği eklendiğinde bu sınıflar silinmez; çevrimdışı çalışma ve
/// önbellek için kalır.

Object? _decodeOrNull(String? encoded) {
  if (encoded == null) return null;
  try {
    return jsonDecode(encoded);
  } on FormatException {
    return null;
  }
}

class LocalChildProfileRepository implements ChildProfileRepository {
  static const storageKey = '${FamilyConfig.storagePrefix}child_profile_v1';
  static const profilesStorageKey =
      '${FamilyConfig.storagePrefix}child_profiles_v2';
  static const activeChildIdStorageKey =
      '${FamilyConfig.storagePrefix}active_child_id_v1';
  static const parentIdStorageKey = '${FamilyConfig.storagePrefix}parent_id_v1';

  final KeyValueStore _store;
  final Random _random = Random.secure();

  LocalChildProfileRepository(this._store);

  @override
  Future<ChildProfile?> load() async {
    final activeId = await loadActiveChildId();
    return activeId == null ? null : loadById(activeId);
  }

  @override
  Future<List<ChildProfile>> loadAll() async {
    final encoded = await _store.read(profilesStorageKey);
    if (encoded != null) {
      try {
        final decoded = jsonDecode(encoded);
        if (decoded is List) {
          final profiles = await _normalizeProfiles([
            for (final item in decoded) ?ChildProfile.tryFromJson(item),
          ]);
          await _storeProfiles(profiles);
          await _ensureActiveChild(profiles);
          return List.unmodifiable(profiles);
        }
      } on FormatException {
        // The v1 record remains available as a recovery source.
      }
    }

    final legacy = ChildProfile.tryFromJson(
      _decodeOrNull(await _store.read(storageKey)),
    );
    if (legacy == null) return const [];
    final migrated = await _normalizeProfiles([legacy]);
    await _storeProfiles(migrated);
    await _ensureActiveChild(migrated);
    return List.unmodifiable(migrated);
  }

  @override
  Future<ChildProfile?> loadById(String childId) async {
    if (childId.isEmpty) return null;
    for (final profile in await loadAll()) {
      if (profile.childId == childId) return profile;
    }
    return null;
  }

  @override
  Future<String?> loadActiveChildId() async {
    final profiles = await loadAll();
    if (profiles.isEmpty) return null;
    final active = await _store.read(activeChildIdStorageKey);
    if (profiles.any((profile) => profile.childId == active)) return active;
    await _store.write(activeChildIdStorageKey, profiles.first.childId);
    return profiles.first.childId;
  }

  @override
  Future<bool> setActiveChildId(String childId) async {
    if (childId.isEmpty || await loadById(childId) == null) return false;
    await _store.write(activeChildIdStorageKey, childId);
    return true;
  }

  @override
  Future<ChildProfile> saveProfile(ChildProfile profile) async {
    final profiles = await loadAll();
    final knownIds = profiles.map((item) => item.childId).toSet();
    final childId = profile.childId.isEmpty
        ? _newId('child', knownIds)
        : profile.childId;
    final parentId = profile.parentId.isNotEmpty
        ? profile.parentId
        : await _parentId(profiles);
    final replacement = profile.copyWith(
      childId: childId,
      parentId: parentId,
      avatar: ChildProfile.avatarIds.contains(profile.avatar)
          ? profile.avatar
          : ChildProfile.defaultAvatar,
    );
    final updated = await _normalizeProfiles([
      ...profiles.where((item) => item.childId != childId),
      replacement,
    ]);
    final saved = updated.firstWhere((item) => item.childId == childId);
    await _storeProfiles(updated);
    await _ensureActiveChild(updated);
    return saved;
  }

  @override
  Future<void> save(ChildProfile profile) async {
    final childId = profile.childId.isEmpty
        ? await loadActiveChildId()
        : profile.childId;
    await saveProfile(profile.copyWith(childId: childId ?? ''));
  }

  @override
  Future<void> delete() async {
    await _store.delete(storageKey);
    await _store.delete(profilesStorageKey);
    await _store.delete(activeChildIdStorageKey);
    await _store.delete(parentIdStorageKey);
  }

  Future<List<ChildProfile>> _normalizeProfiles(
    List<ChildProfile> source,
  ) async {
    final parentId = await _parentId(source);
    final usedIds = <String>{};
    final profiles = <ChildProfile>[];
    for (final profile in source) {
      var childId = profile.childId.trim();
      if (childId.isEmpty || !usedIds.add(childId)) {
        childId = _newId('child', usedIds);
        usedIds.add(childId);
      }
      profiles.add(
        profile.copyWith(
          childId: childId,
          parentId: profile.parentId.isEmpty ? parentId : profile.parentId,
          avatar: ChildProfile.avatarIds.contains(profile.avatar)
              ? profile.avatar
              : ChildProfile.defaultAvatar,
        ),
      );
    }
    return profiles;
  }

  Future<String> _parentId(List<ChildProfile> profiles) async {
    final stored = await _store.read(parentIdStorageKey);
    if (stored != null && stored.isNotEmpty) return stored;
    final existing = profiles
        .map((profile) => profile.parentId)
        .firstWhere((id) => id.isNotEmpty, orElse: () => '');
    final id = existing.isNotEmpty ? existing : _newId('parent', const {});
    await _store.write(parentIdStorageKey, id);
    return id;
  }

  String _newId(String prefix, Set<String> existing) {
    String id;
    do {
      final randomPart = List.generate(
        16,
        (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      id = '$prefix-$randomPart';
    } while (existing.contains(id));
    return id;
  }

  Future<void> _storeProfiles(List<ChildProfile> profiles) => _store.write(
    profilesStorageKey,
    jsonEncode(profiles.map((profile) => profile.toJson()).toList()),
  );

  Future<void> _ensureActiveChild(List<ChildProfile> profiles) async {
    if (profiles.isEmpty) {
      await _store.delete(activeChildIdStorageKey);
      return;
    }
    final active = await _store.read(activeChildIdStorageKey);
    if (!profiles.any((profile) => profile.childId == active)) {
      await _store.write(activeChildIdStorageKey, profiles.first.childId);
    }
  }
}

class LocalConsentRepository implements ConsentRepository {
  static const storageKey = '${FamilyConfig.storagePrefix}consent_v1';

  final KeyValueStore _store;

  LocalConsentRepository(this._store);

  @override
  Future<ConsentRecord?> load() async =>
      ConsentRecord.tryFromJson(_decodeOrNull(await _store.read(storageKey)));

  @override
  Future<void> save(ConsentRecord record) =>
      _store.write(storageKey, jsonEncode(record.toJson()));

  @override
  Future<void> delete() => _store.delete(storageKey);
}

/// PIN özetini saklar. Uygulamada [SecureKeyValueStore] ile kullanılır.
class LocalParentPinRepository implements ParentPinRepository {
  static const pinKey = '${FamilyConfig.storagePrefix}parent_pin_v1';
  static const attemptsKey = '${FamilyConfig.storagePrefix}pin_attempts_v1';

  final KeyValueStore _store;
  final PinHasher _hasher;

  LocalParentPinRepository(this._store, {PinHasher? hasher})
    : _hasher = hasher ?? PinHasher();

  /// PIN tam olarak [FamilyConfig.pinLength] rakamdan mı oluşuyor?
  static bool isValidPin(String pin) =>
      pin.length == FamilyConfig.pinLength &&
      pin.codeUnits.every((unit) => unit >= 0x30 && unit <= 0x39);

  @override
  Future<bool> hasPin() async => await _readRecord() != null;

  @override
  Future<void> setPin(String pin) async {
    if (!isValidPin(pin)) {
      throw ArgumentError(
        'PIN ${FamilyConfig.pinLength} rakamdan oluşmalıdır.',
      );
    }
    final salt = _hasher.newSalt();
    await _store.write(
      pinKey,
      jsonEncode({
        'schemaVersion': FamilyConfig.schemaVersion,
        'algorithm': PinHasher.algorithm,
        'iterations': _hasher.iterations,
        'salt': salt,
        'hash': _hasher.hash(pin, salt),
      }),
    );
    await saveAttemptState(PinAttemptState.none);
  }

  @override
  Future<bool> matches(String pin) async {
    final record = await _readRecord();
    if (record == null) return false;
    final candidate = _hasher.hash(
      pin,
      record.salt,
      iterations: record.iterations,
    );
    return PinHasher.constantTimeEquals(candidate, record.hash);
  }

  @override
  Future<PinAttemptState> loadAttemptState() async {
    final json = _decodeOrNull(await _store.read(attemptsKey));
    if (json is! Map) return PinAttemptState.none;
    final failed = json['failedAttempts'];
    final lockedUntil = json['lockedUntil'];
    return PinAttemptState(
      failedAttempts: failed is int && failed > 0 ? failed : 0,
      lockedUntil: lockedUntil is String
          ? DateTime.tryParse(lockedUntil)
          : null,
    );
  }

  @override
  Future<void> saveAttemptState(PinAttemptState state) async {
    if (state.failedAttempts == 0 && state.lockedUntil == null) {
      await _store.delete(attemptsKey);
      return;
    }
    await _store.write(
      attemptsKey,
      jsonEncode({
        'failedAttempts': state.failedAttempts,
        'lockedUntil': state.lockedUntil?.toIso8601String(),
      }),
    );
  }

  @override
  Future<void> clear() async {
    await _store.delete(pinKey);
    await _store.delete(attemptsKey);
  }

  Future<({String salt, String hash, int iterations})?> _readRecord() async {
    final json = _decodeOrNull(await _store.read(pinKey));
    if (json is! Map) return null;
    final salt = json['salt'];
    final hash = json['hash'];
    final iterations = json['iterations'];
    if (salt is! String || hash is! String || iterations is! int) return null;
    if (iterations < 1) return null;
    return (salt: salt, hash: hash, iterations: iterations);
  }
}

class LocalTrashRepository implements TrashRepository {
  static const storageKey = '${FamilyConfig.storagePrefix}trash_v1';

  final KeyValueStore _store;

  LocalTrashRepository(this._store);

  @override
  Future<List<TrashEntry>> loadAll() async {
    final json = _decodeOrNull(await _store.read(storageKey));
    if (json is! List) return const [];
    final entries = [for (final item in json) ?TrashEntry.tryFromJson(item)]
      ..sort((a, b) => b.deletedAt.compareTo(a.deletedAt));
    return entries;
  }

  @override
  Future<void> add(TrashEntry entry) async {
    final entries = await loadAll();
    await _save([entry, ...entries.where((item) => item.id != entry.id)]);
  }

  @override
  Future<void> remove(String id) async {
    final entries = await loadAll();
    await _save(entries.where((item) => item.id != id).toList());
  }

  @override
  Future<void> clear() => _store.delete(storageKey);

  Future<void> _save(List<TrashEntry> entries) async {
    if (entries.isEmpty) {
      await _store.delete(storageKey);
      return;
    }
    await _store.write(
      storageKey,
      jsonEncode(entries.map((entry) => entry.toJson()).toList()),
    );
  }
}
