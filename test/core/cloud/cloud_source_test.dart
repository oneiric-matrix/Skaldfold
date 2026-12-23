import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skaldfold/core/cloud/cloud_source.dart';
import 'package:skaldfold/data/db/app_database.dart';

class _FakeCloudClient implements CloudFolderClient {
  _FakeCloudClient(this.payloads);

  final Map<String, List<int>> payloads;
  int downloadCount = 0;

  @override
  Future<List<CloudEntry>> listChildren(String folderId) async => const [];

  @override
  Future<File> downloadFile(String fileId, File destination) async {
    downloadCount++;
    await destination.writeAsBytes(payloads[fileId] ?? const []);
    return destination;
  }
}

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late int sourceId;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('skaldfold_cloud_test_');
    db = AppDatabase(NativeDatabase.memory());
    sourceId = await db.into(db.comicSources).insert(
          ComicSourcesCompanion.insert(
            name: 'Google Drive',
            kind: SourceKind.googleDrive,
            uriOrId: 'folder_root',
          ),
        );
  });

  tearDown(() async {
    await db.close();
    await tempDir.delete(recursive: true);
  });

  test('filterComicCloudEntries keeps folders and supported comic files', () {
    const entries = [
      CloudEntry(id: '1', name: 'Marvel', isFolder: true),
      CloudEntry(id: '2', name: 'issue1.cbz', isFolder: false),
      CloudEntry(id: '3', name: 'issue2.cbr', isFolder: false),
      CloudEntry(id: '4', name: 'readme.txt', isFolder: false),
    ];

    final filtered = filterComicCloudEntries(entries);
    expect(filtered.map((e) => e.id).toList(), ['1', '2', '3']);
  });

  test('fetchOrGetCached lazily downloads once and evicts LRU files over limit',
      () async {
    final c1 = await db.upsertComicFromScan(
      sourceId: sourceId,
      relativePathOrId: 'drive_1',
      title: 'Comic 1',
    );
    final c2 = await db.upsertComicFromScan(
      sourceId: sourceId,
      relativePathOrId: 'drive_2',
      title: 'Comic 2',
    );

    final client = _FakeCloudClient({
      'drive_1': List.filled(600, 1),
      'drive_2': List.filled(600, 2),
    });
    final manager = LruCacheManager(
      database: db,
      cacheDirectory: tempDir,
    );

    final f1 = await manager.fetchOrGetCached(
      comicId: c1,
      remoteFileId: 'drive_1',
      fileExtension: 'cbz',
      client: client,
      limitBytes: 1000,
      now: DateTime.utc(2026, 1, 1),
    );
    expect(client.downloadCount, 1);
    expect(await f1.exists(), isTrue);

    // Second open hits local cache without re-downloading.
    await manager.fetchOrGetCached(
      comicId: c1,
      remoteFileId: 'drive_1',
      fileExtension: '.cbz',
      client: client,
      limitBytes: 1000,
      now: DateTime.utc(2026, 1, 2),
    );
    expect(client.downloadCount, 1);

    // Downloading c2 pushes total to 1200 > 1000, evicting c1.
    final f2 = await manager.fetchOrGetCached(
      comicId: c2,
      remoteFileId: 'drive_2',
      fileExtension: '.cbz',
      client: client,
      limitBytes: 1000,
      now: DateTime.utc(2026, 1, 3),
    );
    expect(client.downloadCount, 2);
    expect(await f1.exists(), isFalse);
    expect(await f2.exists(), isTrue);
  });
}
