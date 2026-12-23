import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skaldfold/core/state/library_providers.dart';
import 'package:skaldfold/data/db/app_database.dart';
import 'package:skaldfold/features/settings/settings_screen.dart';

void main() {
  testWidgets('Settings displays + Local button and adds folder to Drift DB',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          comicSourcesStreamProvider.overrideWith((_) => Stream.value(const [])),
          comicsStreamProvider.overrideWith((_) => Stream.value(const [])),
        ],
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    final localBtn = find.text('+ Local');
    await tester.scrollUntilVisible(localBtn, 200);
    await tester.tap(localBtn);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '/comics/marvel');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    final sources = await db.select(db.comicSources).get();
    expect(sources.length, 1);
    expect(sources.first.uriOrId, '/comics/marvel');
    expect(sources.first.name, 'marvel');
  });

  testWidgets('Settings switches Dark Mode to Light Mode via Stitch button',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          comicSourcesStreamProvider.overrideWith((_) => Stream.value(const [])),
          comicsStreamProvider.overrideWith((_) => Stream.value(const [])),
        ],
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Switch to Light'), findsOneWidget);
    await tester.tap(find.text('Switch to Light'));
    await tester.pumpAndSettle();
    expect(find.text('Switch to Dark'), findsOneWidget);
  });
}
