import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skaldfold/core/state/library_providers.dart';
import 'package:skaldfold/data/db/app_database.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late int sourceId;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
    sourceId = await db.into(db.comicSources).insert(
          ComicSourcesCompanion.insert(
            name: 'Local',
            kind: SourceKind.local,
            uriOrId: '/nonexistent_test_dir',
          ),
        );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  test('queue and reading list actions persist and convert cleanly', () async {
    final c1 = await db.upsertComicFromScan(
      sourceId: sourceId,
      relativePathOrId: 'a.cbz',
      title: 'Alpha',
    );
    final c2 = await db.upsertComicFromScan(
      sourceId: sourceId,
      relativePathOrId: 'b.cbz',
      title: 'Beta',
    );

    final actions = container.read(libraryActionsProvider);
    await actions.addToCurrentQueue(c1);
    await actions.addToCurrentQueue(c1); // Duplicate ignored.
    await actions.addToCurrentQueue(c2);

    var queue = await db.select(db.currentQueue).get();
    expect(queue.length, 2);

    final listId = await actions.convertQueueToReadingList('Weekend');
    await actions.addComicToReadingList(listId: listId, comicId: c1); // Duplicate ignored.
    final listItems = await (db.select(db.readingListItems)
          ..where((t) => t.listId.equals(listId)))
        .get();
    expect(listItems.length, 2);

    // Replace queue from reading list.
    await actions.setQueueFromReadingList(listId);
    queue = await db.select(db.currentQueue).get();
    expect(queue.map((e) => e.comicId).toList(), [c1, c2]);

    // Blank list name defaults to Untitled List.
    final defaultListId = await actions.createReadingList('   ');
    final defaultList = await (db.select(db.readingLists)
          ..where((t) => t.id.equals(defaultListId)))
        .getSingle();
    expect(defaultList.name, 'Untitled List');
  });

  test('rescanAllLocalSources marks missing comics for empty/nonexistent source',
      () async {
    await db.upsertComicFromScan(
      sourceId: sourceId,
      relativePathOrId: 'gone.cbz',
      title: 'Gone',
    );
    final actions = container.read(libraryActionsProvider);
    final result = await actions.rescanAllLocalSources();
    expect(result.addedOrUpdatedCount, 0);
    expect(result.markedMissingCount, 1);
  });
}
