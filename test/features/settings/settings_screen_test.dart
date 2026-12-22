import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skaldfold/core/state/library_providers.dart';
import 'package:skaldfold/data/db/app_database.dart';
import 'package:skaldfold/features/settings/settings_screen.dart';

void main() {
  testWidgets('Settings dialog adds a local folder source to Drift DB',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );

    final tile = find.text('Add Local Folder (.cbr / .cbz)');
    await tester.scrollUntilVisible(tile, 200);
    await tester.tap(tile);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '/comics/marvel');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    final sources = await db.select(db.comicSources).get();
    expect(sources.length, 1);
    expect(sources.first.uriOrId, '/comics/marvel');
    expect(sources.first.name, 'marvel');
  });

  testWidgets('Settings shows Sync Now feedback snackbar', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: SettingsScreen()),
      ),
    );

    final syncTile = find.text('Sync Now (LAN / Drive)');
    await tester.scrollUntilVisible(syncTile, 200);
    await tester.tap(syncTile);
    await tester.pump();
    expect(find.text('Sync check triggered.'), findsOneWidget);
  });
}
