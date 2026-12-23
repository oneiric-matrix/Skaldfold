import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skaldfold/data/db/app_database.dart';

void main() {
  late AppDatabase db;
  late int sourceId;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    sourceId = await db.into(db.comicSources).insert(
          ComicSourcesCompanion.insert(
            name: 'Local Comics',
            kind: SourceKind.local,
            uriOrId: '/comics',
          ),
        );
  });

  tearDown(() async {
    await db.close();
  });

  test('upsertComicFromScan inserts new comic and updates existing one',
      () async {
    final id1 = await db.upsertComicFromScan(
      sourceId: sourceId,
      relativePathOrId: 'issue1.cbz',
      title: 'Issue 1',
      author: 'Author A',
      pageCount: 24,
      now: DateTime.utc(2026, 1, 1),
    );

    final id2 = await db.upsertComicFromScan(
      sourceId: sourceId,
      relativePathOrId: 'issue1.cbz',
      title: 'Issue 1 Remastered',
      pageCount: 0,
      now: DateTime.utc(2026, 1, 2),
    );

    expect(id2, id1);
    final row =
        await (db.select(db.comics)..where((t) => t.id.equals(id1))).getSingle();
    expect(row.title, 'Issue 1 Remastered');
    expect(row.author, 'Author A');
    expect(row.pageCount, 24);
    expect(row.isMissing, isFalse);
  });

  test('markMissingComicsForSource preserves progress and auto-relinks on return',
      () async {
    final id = await db.upsertComicFromScan(
      sourceId: sourceId,
      relativePathOrId: 'hollow_creek.cbr',
      title: 'Hollow Creek',
      pageCount: 10,
    );
    await db.updateReadingProgress(
      comicId: id,
      currentPage: 9,
      pageCount: 10,
      now: DateTime.utc(2026, 1, 3),
    );

    final marked = await db.markMissingComicsForSource(
      sourceId: sourceId,
      seenKeys: const {},
      now: DateTime.utc(2026, 1, 4),
    );
    expect(marked, 1);

    // Calling again when already missing should not double-count.
    final markedAgain = await db.markMissingComicsForSource(
      sourceId: sourceId,
      seenKeys: const {},
    );
    expect(markedAgain, 0);

    var row =
        await (db.select(db.comics)..where((t) => t.id.equals(id))).getSingle();
    expect(row.isMissing, isTrue);
    expect(row.currentPage, 9);
    expect(row.isCompleted, isTrue);

    // Auto-relink when file returns.
    await db.upsertComicFromScan(
      sourceId: sourceId,
      relativePathOrId: 'hollow_creek.cbr',
      title: 'Hollow Creek',
      pageCount: 10,
    );
    row =
        await (db.select(db.comics)..where((t) => t.id.equals(id))).getSingle();
    expect(row.isMissing, isFalse);
    expect(row.currentPage, 9);
  });

  test('updateReadingProgress clamps negative page numbers', () async {
    final id = await db.upsertComicFromScan(
      sourceId: sourceId,
      relativePathOrId: 'clamped.cbz',
      title: 'Clamped',
      pageCount: 5,
    );
    await db.updateReadingProgress(
      comicId: id,
      currentPage: -3,
      pageCount: 5,
    );
    final row =
        await (db.select(db.comics)..where((t) => t.id.equals(id))).getSingle();
    expect(row.currentPage, 0);
    expect(row.isCompleted, isFalse);
  });

  test('selectLruEvictionCandidates returns oldest files when over limit',
      () async {
    final c1 = await db.upsertComicFromScan(
      sourceId: sourceId,
      relativePathOrId: 'c1.cbz',
      title: 'C1',
    );
    final c2 = await db.upsertComicFromScan(
      sourceId: sourceId,
      relativePathOrId: 'c2.cbz',
      title: 'C2',
    );
    final c3 = await db.upsertComicFromScan(
      sourceId: sourceId,
      relativePathOrId: 'c3.cbz',
      title: 'C3',
    );

    await db.into(db.cachedFiles).insert(
          CachedFilesCompanion.insert(
            comicId: Value(c1),
            localPath: '/cache/c1.cbz',
            sizeBytes: 600,
            lastOpenedAt: Value(DateTime.utc(2026, 1, 1)),
          ),
        );
    await db.into(db.cachedFiles).insert(
          CachedFilesCompanion.insert(
            comicId: Value(c2),
            localPath: '/cache/c2.cbz',
            sizeBytes: 500,
            lastOpenedAt: Value(DateTime.utc(2026, 1, 2)),
          ),
        );
    await db.into(db.cachedFiles).insert(
          CachedFilesCompanion.insert(
            comicId: Value(c3),
            localPath: '/cache/c3.cbz',
            sizeBytes: 400,
            lastOpenedAt: Value(DateTime.utc(2026, 1, 3)),
          ),
        );

    expect(await db.selectLruEvictionCandidates(limitBytes: 2000), isEmpty);

    final toEvict = await db.selectLruEvictionCandidates(limitBytes: 900);
    expect(toEvict.map((f) => f.comicId).toList(), [c1]);
  });
}
