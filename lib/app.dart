import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skaldfold/core/auth/auth_service.dart';
import 'package:skaldfold/core/theme/panel_pop_theme.dart';
import 'package:skaldfold/core/widgets/connectivity_banner.dart';
import 'package:skaldfold/features/auth/auth_screens.dart';
import 'package:skaldfold/features/library/detail_queue_list_screens.dart';
import 'package:skaldfold/features/library/downloads_screen.dart';
import 'package:skaldfold/features/library/home_screen.dart';
import 'package:skaldfold/features/reader/reader_screen.dart';
import 'package:skaldfold/features/settings/settings_screen.dart';

class _AuthRefreshListenable extends ChangeNotifier {
  _AuthRefreshListenable(Ref ref) {
    _sub = ref.listen<bool>(
      authControllerProvider.select((s) => s != null),
      (_, __) => notifyListeners(),
    );
  }

  late final ProviderSubscription<bool> _sub;

  @override
  void dispose() {
    _sub.close();
    super.dispose();
  }
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final refreshListenable = _AuthRefreshListenable(ref);
  ref.onDispose(refreshListenable.dispose);

  final router = GoRouter(
    initialLocation:
        ref.read(authControllerProvider) == null ? '/signin' : '/home',
    refreshListenable: refreshListenable,
    redirect: (context, state) {
      final isSignedIn = ref.read(authControllerProvider) != null;
      final isAuthRoute =
          state.matchedLocation == '/signin' || state.matchedLocation == '/signup';
      if (!isSignedIn && !isAuthRoute) {
        return '/signin';
      }
      if (isSignedIn && isAuthRoute) {
        return '/home';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/signin',
        builder: (_, __) => const SignInScreen(),
      ),
      GoRoute(
        path: '/signup',
        builder: (_, __) => const SignUpScreen(),
      ),
      GoRoute(
        path: '/home',
        builder: (_, __) => const HomeScreen(),
      ),
      GoRoute(
        path: '/comic/:id',
        builder: (_, state) => ComicDetailScreen(
          comicId: state.pathParameters['id'] ?? '0',
        ),
      ),
      GoRoute(
        path: '/queue',
        builder: (_, __) => const CurrentQueueScreen(),
      ),
      GoRoute(
        path: '/downloads',
        builder: (_, __) => const DownloadsScreen(),
      ),
      GoRoute(
        path: '/list/:id',
        builder: (_, state) => ReadingListScreen(
          listId: state.pathParameters['id'] ?? 'new',
        ),
      ),
      GoRoute(
        path: '/reader/:id',
        builder: (_, state) => ReaderScreen(
          comicId: state.pathParameters['id'] ?? '0',
        ),
      ),
      GoRoute(
        path: '/settings',
        builder: (_, __) => const SettingsScreen(),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

class SkaldfoldApp extends ConsumerWidget {
  const SkaldfoldApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final router = ref.watch(appRouterProvider);

    return MaterialApp.router(
      title: 'Skaldfold',
      debugShowCheckedModeBanner: false,
      theme: PanelPopTheme.light(),
      darkTheme: PanelPopTheme.dark(),
      themeMode: themeMode,
      routerConfig: router,
      builder: (context, child) =>
          ConnectivityBanner(child: child ?? const SizedBox.shrink()),
    );
  }
}
