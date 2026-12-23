import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skaldfold/core/sync/app_sync_service.dart';
import 'package:skaldfold/core/sync/sync_engine.dart';
import 'package:skaldfold/data/db/app_database.dart';

void main() {
  test('sync snapshots merge progress (LWW) and reading lists across devices',
      () async {
    final ipadDb = AppDatabase(NativeDatabase.memory());
    final androidDb = AppDatabase(NativeDatabase.memory());
    addTearDown(() async {
      await ipadDb.close();
      await androidDb.close();
    });

    final ipadSource = await ipadDb.into(ipadDb.comicSources).insert(
          ComicSourcesCompanion.insert(
            name: 'Drive',
            kind: SourceKind.googleDrive,
            uriOrId: 'root',
          ),
        );
    final androidSource = await androidDb.into(androidDb.comicSources).insert(
          ComicSourcesCompanion.insert(
            name: 'Drive',
            kind: SourceKind.googleDrive,
            uriOrId: 'root',
          ),
        );

    final tOld = DateTime.utc(2026, 1, 1, 10);
    final tNew = DateTime.utc(2026, 1, 1, 12);

    final ipadComicId = await ipadDb.upsertComicFromScan(
      sourceId: ipadSource,
      relativePathOrId: 'drive-file-1',
      title: 'Secret Wars #1',
      pageCount: 30,
      now: tOld,
    );
    await ipadDb.updateReadingProgress(
      comicId: ipadComicId,
      currentPage: 15,
      pageCount: 30,
      now: tNew,
    );
    final listId = await ipadDb.into(ipadDb.readingLists).insert(
          ReadingListsCompanion.insert(name: 'Weekend'),
        );
    await ipadDb.into(ipadDb.readingListItems).insert(
          ReadingListItemsCompanion.insert(
            listId: listId,
            comicId: ipadComicId,
            position: 0,
          ),
        );

    final androidComicId = await androidDb.upsertComicFromScan(
      sourceId: androidSource,
      relativePathOrId: 'drive-file-1',
      title: 'Secret Wars #1',
      pageCount: 30,
      now: tOld,
    );
    await androidDb.updateReadingProgress(
      comicId: androidComicId,
      currentPage: 4,
      pageCount: 30,
      now: tOld,
    );

    final ipadSnap = await buildLocalSyncSnapshot(ipadDb, deviceId: 'ipad');
    final androidSnap =
        await buildLocalSyncSnapshot(androidDb, deviceId: 'android');
    final merged = mergeSnapshots(androidSnap, ipadSnap);

    final applied = await applyMergedSyncSnapshot(androidDb, merged);
    expect(applied, 2); // 1 progress update + 1 reading list item

    final updatedComic = await (androidDb.select(androidDb.comics)
          ..where((t) => t.id.equals(androidComicId)))
        .getSingle();
    expect(updatedComic.currentPage, 15);

    final androidLists = await androidDb.select(androidDb.readingLists).get();
    expect(androidLists.map((l) => l.name), contains('Weekend'));
    final androidItems = await androidDb.select(androidDb.readingListItems).get();
    expect(androidItems.length, 1);
    expect(androidItems.first.comicId, androidComicId);
  });
}
