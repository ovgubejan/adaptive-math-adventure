import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../progress/level_progression_service.dart';

import '../content/level_catalog.dart';
import '../family/navigation/family_navigation.dart';
import '../screens/level_selection_screen.dart';
import '../screens/main_menu_screen.dart';
import '../screens/play_session_screen.dart';
import '../screens/session_results_screen.dart';

/// [family] verilirse ebeveyn modülü devreye girer: ilk açılış kurulumu, rol
/// seçimi ve ebeveyn bölümü rotaları eklenir, her rota erişim kuralına göre
/// korunur. Verilmezse yönlendirici eskisi gibi çalışır.
///
/// YENİ ROTA EKLERKEN: rotanın desenini `FamilyRoutes.access` içine de
/// ekleyin (lib/family/navigation/family_navigation.dart).
GoRouter createAppRouter({
  String? initialLocation,
  FamilyNavigation? family,
}) => GoRouter(
  initialLocation: initialLocation ?? family?.initialLocation ?? '/',
  refreshListenable: family?.refreshListenable,
  redirect: family?.redirect,
  routes: [
    GoRoute(
      path: '/',
      builder: (context, state) =>
          family?.wrapChildHome(const MainMenuScreen()) ??
          const MainMenuScreen(),
    ),
    GoRoute(
      path: '/levels',
      builder: (context, state) => LevelSelectionScreen(
        showUnavailableMessage: state.uri.queryParameters['unavailable'] == '1',
      ),
    ),
    GoRoute(
      path: '/demo',
      builder: (context, state) =>
          const PlaySessionScreen(levelId: 'activity-demo', demoMode: true),
    ),
    GoRoute(
      path: '/play/:levelId',
      redirect: (context, state) {
        final levelId = state.pathParameters['levelId'];
        return levelId != null &&
                (context.read<LevelProgressionService?>()?.canLaunch(levelId) ??
                    LevelCatalog.canLaunch(levelId))
            ? null
            : '/levels?unavailable=1';
      },
      pageBuilder: (context, state) => CustomTransitionPage<void>(
        key: state.pageKey,
        child: PlaySessionScreen(levelId: state.pathParameters['levelId']!),
        transitionsBuilder: (context, animation, secondaryAnimation, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    ),
    GoRoute(
      path: '/results',
      builder: (context, state) => SessionResultsScreen(
        sessionContext: state.extra is Map<String, Object?>
            ? state.extra as Map<String, Object?>
            : null,
      ),
    ),
    ...?family?.routes,
  ],
  errorBuilder: (context, state) =>
      LevelSelectionScreen(showUnavailableMessage: true),
);
