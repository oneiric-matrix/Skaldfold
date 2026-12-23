import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:skaldfold/core/cloud/cloud_source.dart';
import 'package:skaldfold/core/scanner/folder_scanner.dart';
import 'package:skaldfold/data/db/app_database.dart';

class _FakeDriveClient implements CloudFolderClient {
  _FakeDriveClient(this.tree);

  final Map<String, List<CloudEntry>> tree;

  @override
  Future<List<CloudEntry>> listChildren(String folderId) async {
    return tree[folderId] ?? const [];
  }

  @override
  Future<File> downloadFile(String fileId, File destination) async {
    final archive = Archive()
      ..addFile(ArchiveFile('001.jpg', 4, [0xFF, 0xD8, 0xFF, 0xE0]));
    await destination.parent.create(recursive: true);
    await destination.writeAsBytes(ZipEncoder().encode(archive));
    return destination;
  }
}

void main() {
  late Directory tempDir;
  late Directory comicsDir;
  late Directory coversDir;
  late AppDatabase db;
  late ComicSource source;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('skaldfold_scanner_test_');
    comicsDir = Directory(p.join(tempDir.path, 'comics'))..createSync();
    coversDir = Directory(p.join(tempDir.path, 'covers'));
    db = AppDatabase(NativeDatabase.memory());

    final sourceId = await db.into(db.comicSources).insert(
          ComicSourcesCompanion.insert(
            name: 'Test Folder',
            kind: SourceKind.local,
            uriOrId: comicsDir.path,
          ),
        );
    source = await (db.select(db.comicSources)
          ..where((t) => t.id.equals(sourceId)))
        .getSingle();
  });

  tearDown(() async {
    await db.close();
    await tempDir.delete(recursive: true);
  });

  Future<File> writeSampleCbz(String fileName, {String? title}) async {
    final archive = Archive()
      ..addFile(ArchiveFile.bytes('page1.jpg', [1, 2, 3]))
      ..addFile(ArchiveFile.bytes('page2.jpg', [4, 5, 6]));
    if (title != null) {
      archive.addFile(
        ArchiveFile.string(
          'ComicInfo.xml',
          '<ComicInfo><Title>$title</Title><Writer>Skald</Writer></ComicInfo>',
        ),
      );
    }
    final file = File(p.join(comicsDir.path, fileName));
    await file.writeAsBytes(ZipEncoder().encode(archive));
    return file;
  }

  test('helper functions validate comic extensions and derive titles', () {
    expect(isSupportedComicFile('a.cbz'), isTrue);
    expect(isSupportedComicFile('a.CBR'), isTrue);
    expect(isSupportedComicFile('a.pdf'), isFalse);
    expect(deriveTitleFromFilename('rune_keepers-01.cbz'), 'rune keepers 01');
  });

  test('scanLocalSource adds comics, extracts covers, marks missing, and relinks',
      () async {
    final f1 = await writeSampleCbz('rune_keepers_01.cbz', title: 'Rune Keepers #1');
    await writeSampleCbz('plain-issue.cbz');
    await File(p.join(comicsDir.path, 'ignore.txt')).writeAsString('nope');

    final scanner = FolderScanner(
      database: db,
      coversDirectory: coversDir,
    );

    final firstScan = await scanner.scanLocalSource(source);
    expect(firstScan.addedOrUpdatedCount, 2);
    expect(firstScan.markedMissingCount, 0);
    expect(firstScan.errors, isEmpty);

    final allComics = await db.select(db.comics).get();
    expect(allComics.length, 2);
    final rune = allComics.firstWhere((c) => c.title == 'Rune Keepers #1');
    expect(rune.author, 'Skald');
    expect(rune.pageCount, 2);
    expect(rune.coverPath, isNotNull);
    expect(await File(rune.coverPath!).exists(), isTrue);

    // Save progress on rune, then delete the file and rescan.
    await db.updateReadingProgress(
      comicId: rune.id,
      currentPage: 1,
      pageCount: 2,
    );
    await f1.delete();

    final secondScan = await scanner.scanLocalSource(source);
    expect(secondScan.markedMissingCount, 1);
    final missingRow =
        await (db.select(db.comics)..where((t) => t.id.equals(rune.id)))
            .getSingle();
    expect(missingRow.isMissing, isTrue);
    expect(missingRow.currentPage, 1);

    // Restore file and confirm auto-relink.
    await writeSampleCbz('rune_keepers_01.cbz', title: 'Rune Keepers #1');
    final thirdScan = await scanner.scanLocalSource(source);
    expect(thirdScan.addedOrUpdatedCount, 2);
    final relinked =
        await (db.select(db.comics)..where((t) => t.id.equals(rune.id)))
            .getSingle();
    expect(relinked.isMissing, isFalse);
    expect(relinked.currentPage, 1);
  });

  test('scanLocalSource records archive read errors without crashing',
      () async {
    await File(p.join(comicsDir.path, 'unreadable.cbr')).writeAsBytes([1, 2, 3]);
    final scanner = FolderScanner(database: db);
    final result = await scanner.scanLocalSource(source);
    expect(result.addedOrUpdatedCount, 0);
    expect(result.errors.length, 1);
  });

  test('scanGoogleDriveSource recursively indexes .cbr and .cbz files',
      () async {
    final driveSourceId = await db.into(db.comicSources).insert(
          ComicSourcesCompanion.insert(
            name: 'Drive Comics',
            kind: SourceKind.googleDrive,
            uriOrId: '11AqyYEdPcPVBsCR9c3EOGJPqycRpQC6T',
          ),
        );
    final driveSource = await (db.select(db.comicSources)
          ..where((t) => t.id.equals(driveSourceId)))
        .getSingle();

    final fakeDrive = _FakeDriveClient({
      '11AqyYEdPcPVBsCR9c3EOGJPqycRpQC6T': [
        const CloudEntry(id: 'sub1', name: 'Series A', isFolder: true),
        const CloudEntry(id: 'f1', name: 'batman_01.cbz', isFolder: false),
        const CloudEntry(id: 'ignored', name: 'notes.txt', isFolder: false),
      ],
      'sub1': [
        const CloudEntry(id: 'f2', name: 'saga_02.cbr', isFolder: false),
      ],
    });

    final scanner = FolderScanner(database: db);
    final result = await scanner.scanGoogleDriveSource(driveSource, fakeDrive);
    expect(result.addedOrUpdatedCount, 2);
    expect(result.markedMissingCount, 0);
    expect(result.errors, isEmpty);

    final indexed = await (db.select(db.comics)
          ..where((t) => t.sourceId.equals(driveSourceId)))
        .get();
    expect(indexed.map((c) => c.title).toSet(), {'batman 01', 'saga 02'});
  });

  test(
      'reconcileGoogleDriveSource adds new pending, leaves existing untouched, '
      'and marks missing non-downloaded grey before sequential scan', () async {
    final driveSourceId = await db.into(db.comicSources).insert(
          ComicSourcesCompanion.insert(
            name: 'Drive Reconcile',
            kind: SourceKind.googleDrive,
            uriOrId: 'root-folder',
          ),
        );
    final driveSource = await (db.select(db.comicSources)
          ..where((t) => t.id.equals(driveSourceId)))
        .getSingle();

    final t0 = DateTime.utc(2026, 1, 1);
    final t1 = DateTime.utc(2026, 1, 2);

    // Existing scanned comic that stays in folder (should NOT be touched).
    final existingId = await db.upsertComicFromScan(
      sourceId: driveSourceId,
      relativePathOrId: 'keep-me',
      title: 'Original Title',
      author: 'Original Author',
      scanCompleted: true,
      now: t0,
    );
    // Missing comic NOT downloaded (should be marked missing/grey).
    final missingId = await db.upsertComicFromScan(
      sourceId: driveSourceId,
      relativePathOrId: 'gone-not-dl',
      title: 'Gone Not Downloaded',
      scanCompleted: true,
      now: t0,
    );
    // Missing comic IS downloaded (should stay active).
    final cachedMissingId = await db.upsertComicFromScan(
      sourceId: driveSourceId,
      relativePathOrId: 'gone-dl',
      title: 'Gone Downloaded',
      scanCompleted: true,
      now: t0,
    );
    await db.into(db.cachedFiles).insert(
          CachedFilesCompanion.insert(
            comicId: Value(cachedMissingId),
            localPath: 'idb://gone-dl',
            sizeBytes: 1024,
          ),
        );

    final fakeDrive = _FakeDriveClient({
      'root-folder': [
        const CloudEntry(id: 'keep-me', name: 'different_name.cbz', isFolder: false),
        const CloudEntry(id: 'brand-new', name: 'new_issue_01.cbz', isFolder: false),
      ],
    });

    final scanner = FolderScanner(database: db);
    final reconciled = await scanner.reconcileGoogleDriveSource(
      driveSource,
      fakeDrive,
      now: t1,
    );

    expect(reconciled.addedCount, 1);
    expect(reconciled.markedMissingCount, 1);

    final kept = await (db.select(db.comics)
          ..where((t) => t.id.equals(existingId)))
        .getSingle();
    expect(kept.title, 'Original Title');
    expect(kept.author, 'Original Author');
    expect(kept.scanCompleted, isTrue);
    expect(kept.isMissing, isFalse);

    final missing = await (db.select(db.comics)
          ..where((t) => t.id.equals(missingId)))
        .getSingle();
    expect(missing.isMissing, isTrue);

    final cachedMissing = await (db.select(db.comics)
          ..where((t) => t.id.equals(cachedMissingId)))
        .getSingle();
    expect(cachedMissing.isMissing, isFalse);

    final brandNew = await (db.select(db.comics)
          ..where((t) => t.relativePathOrId.equals('brand-new')))
        .getSingle();
    expect(brandNew.scanCompleted, isFalse);
    expect(brandNew.isMissing, isFalse);

    // Phase 2: scan pending items one by one and verify scanCompleted flips true.
    final events = <String>[];
    final pendingRes = await scanner.scanPendingGoogleDriveComics(
      driveSource,
      fakeDrive,
      entryNamesById: reconciled.entryNamesById,
      now: t1,
      onScanningChanged: (id, isScanning) {
        events.add('$id:$isScanning');
      },
    );
    expect(pendingRes.scannedCount, 1);
    expect(events, ['${brandNew.id}:true', '${brandNew.id}:false']);

    final scannedNew = await (db.select(db.comics)
          ..where((t) => t.id.equals(brandNew.id)))
        .getSingle();
    expect(scannedNew.scanCompleted, isTrue);
  });

  test(
      'scanning stops with zero changes when offline and skips active reader comic',
      () async {
    final driveSourceId = await db.into(db.comicSources).insert(
          ComicSourcesCompanion.insert(
            name: 'Drive Offline',
            kind: SourceKind.googleDrive,
            uriOrId: 'offline-root',
          ),
        );
    final driveSource = await (db.select(db.comicSources)
          ..where((t) => t.id.equals(driveSourceId)))
        .getSingle();

    final fakeDrive = _FakeDriveClient({
      'offline-root': [
        const CloudEntry(id: 'c1', name: 'comic_1.cbz', isFolder: false),
        const CloudEntry(id: 'c2', name: 'comic_2.cbz', isFolder: false),
      ],
    });
    final scanner = FolderScanner(database: db);

    // Offline reconcile makes zero DB changes.
    final offlineRec = await scanner.reconcileGoogleDriveSource(
      driveSource,
      fakeDrive,
      isOnline: () => false,
    );
    expect(offlineRec.addedCount, 0);
    expect(offlineRec.markedMissingCount, 0);
    expect(
      await (db.select(db.comics)..where((t) => t.sourceId.equals(driveSourceId)))
          .get(),
      isEmpty,
    );

    // Online reconcile adds both pending comics.
    await scanner.reconcileGoogleDriveSource(
      driveSource,
      fakeDrive,
      isOnline: () => true,
    );
    final rows = await (db.select(db.comics)
          ..where((t) => t.sourceId.equals(driveSourceId)))
        .get();
    expect(rows.length, 2);
    final openReaderId = rows.first.id;
    final otherId = rows.last.id;

    // Pending scan skips the comic currently open in Reader.
    final skipRes = await scanner.scanPendingGoogleDriveComics(
      driveSource,
      fakeDrive,
      isOnline: () => true,
      shouldSkipComic: (id) => id == openReaderId,
    );
    expect(skipRes.scannedCount, 1);

    final openRow = await (db.select(db.comics)
          ..where((t) => t.id.equals(openReaderId)))
        .getSingle();
    final otherRow = await (db.select(db.comics)
          ..where((t) => t.id.equals(otherId)))
        .getSingle();
    expect(openRow.scanCompleted, isFalse);
    expect(otherRow.scanCompleted, isTrue);

    // Going offline before pending scan leaves the skipped comic untouched.
    final offlinePending = await scanner.scanPendingGoogleDriveComics(
      driveSource,
      fakeDrive,
      isOnline: () => false,
    );
    expect(offlinePending.scannedCount, 0);
    final stillPending = await (db.select(db.comics)
          ..where((t) => t.id.equals(openReaderId)))
        .getSingle();
    expect(stillPending.scanCompleted, isFalse);
  });
}
