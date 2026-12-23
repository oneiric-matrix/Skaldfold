import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skaldfold/app.dart';
import 'package:skaldfold/core/auth/auth_service.dart';
import 'package:skaldfold/core/state/library_providers.dart';
import 'package:skaldfold/core/widgets/comic_card.dart';
import 'package:skaldfold/data/db/app_database.dart';

void main() {
  testWidgets('Signed-out app starts on Stitch Sign In in dark mode',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          comicsStreamProvider.overrideWith((_) => Stream.value(const [])),
          readingListsStreamProvider.overrideWith((_) => Stream.value(const [])),
          currentQueueStreamProvider.overrideWith((_) => Stream.value(const [])),
          comicSourcesStreamProvider.overrideWith((_) => Stream.value(const [])),
          cachedComicIdsProvider.overrideWith((_) => Stream.value(const <int>{})),
          readingListComicIdsProvider.overrideWith(
            (_) => Stream.value(const <int, Set<int>>{}),
          ),
          authControllerProvider.overrideWith(
            (_) => AuthController(enableGoogleSignIn: false),
          ),
        ],
        child: const SkaldfoldApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('WELCOME BACK TO SKALDFOLD'), findsOneWidget);
    expect(find.text('ISSUE #01'), findsOneWidget);
    expect(find.text('Login with Gmail'), findsOneWidget);
    expect(find.text('Login with Apple'), findsOneWidget);

    final materialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(materialApp.themeMode, ThemeMode.dark);
  });

  testWidgets('Signed-in Home shows empty library (no dummy comics)',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          comicsStreamProvider.overrideWith((_) => Stream.value(const [])),
          readingListsStreamProvider.overrideWith((_) => Stream.value(const [])),
          currentQueueStreamProvider.overrideWith((_) => Stream.value(const [])),
          comicSourcesStreamProvider.overrideWith((_) => Stream.value(const [])),
          cachedComicIdsProvider.overrideWith((_) => Stream.value(const <int>{})),
          readingListComicIdsProvider.overrideWith(
            (_) => Stream.value(const <int, Set<int>>{}),
          ),
          authControllerProvider.overrideWith(
            (_) => AuthController(
              initialSession: const AuthSession(
                username: 'skald',
                email: 'skald@example.com',
                provider: AuthProviderKind.local,
              ),
              enableGoogleSignIn: false,
            ),
          ),
        ],
        child: const SkaldfoldApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('ACTIVE ITEMS'), findsOneWidget);
    expect(find.text('Rescan'), findsOneWidget);
    expect(find.text('No comics yet'), findsOneWidget);
    expect(find.text('Queue (0)'), findsOneWidget);
  });

  testWidgets('Missing ComicCard ignores tap and long-press', (tester) async {
    var tapped = false;
    var longPressed = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 140,
            height: 200,
            child: ComicCard(
              title: 'Hollow Creek',
              progress: 0.4,
              isMissing: true,
              onTap: () => tapped = true,
              onLongPress: () => longPressed = true,
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Hollow Creek'), warnIfMissed: false);
    await tester.longPress(find.text('Hollow Creek'), warnIfMissed: false);
    expect(tapped, isFalse);
    expect(longPressed, isFalse);
  });

  testWidgets('Settings toggles dark/light mode via Switch to Light button',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          comicsStreamProvider.overrideWith((_) => Stream.value(const [])),
          readingListsStreamProvider.overrideWith((_) => Stream.value(const [])),
          currentQueueStreamProvider.overrideWith((_) => Stream.value(const [])),
          comicSourcesStreamProvider.overrideWith((_) => Stream.value(const [])),
          cachedComicIdsProvider.overrideWith((_) => Stream.value(const <int>{})),
          readingListComicIdsProvider.overrideWith(
            (_) => Stream.value(const <int, Set<int>>{}),
          ),
          authControllerProvider.overrideWith(
            (_) => AuthController(
              initialSession: const AuthSession(
                username: 'skald',
                email: 'skald@example.com',
                provider: AuthProviderKind.local,
              ),
              enableGoogleSignIn: false,
            ),
          ),
        ],
        child: const SkaldfoldApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    expect(find.text('Switch to Light'), findsOneWidget);
    await tester.tap(find.text('Switch to Light'));
    await tester.pumpAndSettle();
    expect(find.text('Switch to Dark'), findsOneWidget);
  });
}
