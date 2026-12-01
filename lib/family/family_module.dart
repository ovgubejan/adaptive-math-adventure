import 'package:flutter/foundation.dart';
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';
import '../progress/child_data_gate.dart';

import 'application/family_controller.dart';
import 'application/active_child_provider.dart';
import 'data/child_data_module.dart';
import 'data/key_value_store.dart';
import 'data/local_family_repositories.dart';
import 'family_config.dart';
import 'navigation/family_navigation.dart';

/// Ebeveyn modÃ¼lÃ¼nÃ¼n uygulamaya baÄŸlandÄ±ÄŸÄ± TEK nokta.
///
/// `main.dart` yalnÄ±zca ÅŸunu yapar:
///
/// ```dart
/// final family = FamilyModule.local();
/// ... providers: [ ...diÄŸerleri, ...family.providers ]
/// ```
///
/// ModÃ¼lÃ¼n geri kalanÄ± `lib/family/` altÄ±ndadÄ±r. AyrÄ±ntÄ± ve kurallar:
/// docs/ebeveyn-modulu/EBEVEYN_MODULU.md
class FamilyModule {
  final FamilyController controller;
  final FamilyNavigation navigation;
  final KeyValueStore _preferences;
  final ChildDataRegistry _registry;

  FamilyModule._(this.controller, this._preferences, this._registry)
    : navigation = FamilyNavigation(controller);

  /// GeliÅŸtirici modu yalnÄ±zca debug derlemede ve
  /// `--dart-define=FAMILY_DEV_MODE=true` verildiÄŸinde aÃ§Ä±lÄ±r. YayÄ±n
  /// (release) derlemesinde bu ifade derleme zamanÄ±nda `false` olur.
  static bool get devModeEnabled => kDebugMode && FamilyConfig.devModeRequested;

  /// Ã‡ocuÄŸa ait veri tutan yerel modÃ¼llerin listesi.
  ///
  /// OYUN/SEVÄ°YE EKÄ°BÄ° Ä°Ã‡Ä°N: Ã‡ocuk hakkÄ±nda yeni bir yerel veri saklamaya
  /// baÅŸladÄ±ÄŸÄ±nÄ±zda buraya bir satÄ±r ekleyin. `test/family/` altÄ±ndaki
  /// depolama denetimi testi, kayÄ±tsÄ±z anahtarlarÄ± yakalamak iÃ§in vardÄ±r.
  static List<ChildDataModule> defaultChildDataModules(KeyValueStore store) => [
    StorageKeysDataModule(
      id: 'sessionResults',
      displayName: 'Oturum geÃ§miÅŸi',
      // LocalSessionResultPersistence'Ä±n depolama anahtarÄ±.
      keys: {'adaptiveMathAdventure.sessionResults.v1'},
      store: store,
    ),
    StorageKeysDataModule(
      id: 'adaptiveProgress',
      displayName: 'Ã–ÄŸrenme ilerlemesi',
      // LocalAdaptiveProgressRepository'nin depolama anahtarÄ±.
      keys: {'adaptiveMathAdventure.learningProgress.v1'},
      store: store,
    ),
    StorageKeysDataModule(
      id: 'screenTime',
      displayName: 'Ekran süresi',
      keys: {'adaptiveMathAdventure.screenTime.v1'},
      store: store,
    ),
  ];

  /// Cihazda yerel depolarla Ã§alÄ±ÅŸan modÃ¼l.
  ///
  /// [preferences] genel yerel depo (shared_preferences), [secureStore] PIN
  /// Ã¶zeti iÃ§in gÃ¼venli depodur. Testler bellek iÃ§i depo verebilir.
  factory FamilyModule.local({
    KeyValueStore? preferences,
    KeyValueStore? secureStore,
    List<ChildDataModule>? childDataModules,
    ChildDataGate? dataGate,
    DateTime Function()? clock,
    bool? devMode,
  }) {
    final prefs = preferences ?? SharedPreferencesKeyValueStore();
    final secure = secureStore ?? SecureKeyValueStore();
    final registry = ChildDataRegistry(
      childDataModules ?? defaultChildDataModules(prefs),
    );
    final controller = FamilyController(
      dataGate: dataGate,
      profiles: LocalChildProfileRepository(prefs),
      consents: LocalConsentRepository(prefs),
      pins: LocalParentPinRepository(secure),
      trash: LocalTrashRepository(prefs),
      childData: registry,
      wipeDevice: ({required bool keepTrash}) =>
          _wipeLocalStorage(prefs, secure, keepTrash: keepTrash),
      clock: clock,
      devMode: devMode ?? devModeEnabled,
    );
    return FamilyModule._(controller, prefs, registry);
  }

  /// `MultiProvider` listesine eklenecek saÄŸlayÄ±cÄ±lar. Denetleyiciyi
  /// oluÅŸturur ve kayÄ±tlÄ± durumu yÃ¼klemeye baÅŸlar.
  List<SingleChildWidget> get providers => [
    ChangeNotifierProvider<FamilyController>.value(value: controller),
    ListenableProvider<ActiveChildProvider>.value(value: controller),
    Provider<FamilyNavigation>.value(value: navigation),
  ];

  /// KayÄ±tlÄ± durumu yÃ¼kler. `main.dart` bunu beklemeden Ã§aÄŸÄ±rÄ±r; yÃ¼kleme
  /// bitene kadar yÃ¶nlendirici aÃ§Ä±lÄ±ÅŸ ekranÄ±nÄ± gÃ¶sterir.
  Future<void> start() async {
    await controller.load();
    if (!kDebugMode) return;
    try {
      final unknown = await unregisteredStorageKeys(_preferences, _registry);
      if (unknown.isNotEmpty) {
        debugPrint(
          '[family] UYARI: KayÄ±tlÄ± olmayan yerel depolama anahtarlarÄ±: '
          '$unknown. Ã‡ocuÄŸa ait veri iÃ§eriyorlarsa '
          'FamilyModule.defaultChildDataModules listesine ekleyin '
          '(docs/ebeveyn-modulu/OYUN_EKIBI_KILAVUZU.md).',
        );
      }
    } catch (error) {
      debugPrint('[family] Depolama denetimi yapÄ±lamadÄ±: $error');
    }
  }

  /// Ne ebeveyn modÃ¼lÃ¼ne ne de kayÄ±tlÄ± bir veri modÃ¼lÃ¼ne ait olan yerel
  /// depolama anahtarlarÄ±. BoÅŸ olmasÄ± beklenir.
  static Future<Set<String>> unregisteredStorageKeys(
    KeyValueStore preferences,
    ChildDataRegistry registry,
  ) async {
    final owned = registry.ownedStorageKeys;
    return {
      for (final key in await preferences.keys())
        if (!key.startsWith(FamilyConfig.storagePrefix) && !owned.contains(key))
          key,
    };
  }

  /// "Her ÅŸeyi sil": uygulamanÄ±n yerel deposunda kalan HER anahtarÄ± siler
  /// (kayÄ±tsÄ±z modÃ¼llerin verisi dahil). YalnÄ±zca [keepTrash] doÄŸruysa
  /// Silinenler kaydÄ± korunur.
  static Future<void> _wipeLocalStorage(
    KeyValueStore preferences,
    KeyValueStore secure, {
    required bool keepTrash,
  }) async {
    for (final key in await preferences.keys()) {
      if (keepTrash && key == LocalTrashRepository.storageKey) continue;
      await preferences.delete(key);
    }
    for (final key in await secure.keys()) {
      if (key.startsWith(FamilyConfig.storagePrefix)) await secure.delete(key);
    }
  }
}
