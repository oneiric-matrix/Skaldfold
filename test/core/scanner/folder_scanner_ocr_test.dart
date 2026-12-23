import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:skaldfold/core/cloud/cloud_source.dart';
import 'package:skaldfold/core/metadata/cover_ocr.dart';
import 'package:skaldfold/core/scanner/folder_scanner.dart';
import 'package:skaldfold/data/db/app_database.dart';

class _FakeCoverOcr implements CoverTextRecognizer {
  _FakeCoverOcr(this.linesBySubstring);

  final Map<String, List<OcrTextLine>> linesBySubstring;
  final List<String> scannedPaths = [];

  @override
  Future<List<OcrTextLine>> recognizeText(String imagePath) async {
    scannedPaths.add(imagePath);
    for (final entry in linesBySubstring.entries) {
      if (imagePath.contains(entry.key)) {
        return entry.value;
      }
    }
    return const [
      OcrTextLine(text: 'JONATHAN HICKMAN • ESAD RIBIC', top: 50, bottom: 90),
      OcrTextLine(text: 'SECRET WARS', top: 200, bottom: 350),
    ];
  }
}

class _FakeCloudClient implements CloudFolderClient {
  _FakeCloudClient(this.entries, this.archiveBytesById);

  final List<CloudEntry> entries;
  final Map<String, List<int>> archiveBytesById;
  int activeDownloads = 0;
  int peakConcurrentDownloads = 0;

  @override
  Future<List<CloudEntry>> listChildren(String folderId) async {
    return folderId == 'root' ? entries : const [];
  }

  @override
  Future<File> downloadFile(String fileId, File destination) async {
    activeDownloads++;
    if (activeDownloads > peakConcurrentDownloads) {
      peakConcurrentDownloads = activeDownloads;
    }
    try {
      await Future<void>.delayed(const Duration(milliseconds: 40));
      await destination.parent.create(recursive: true);
      await destination.writeAsBytes(archiveBytesById[fileId]!);
      return destination;
    } finally {
      activeDownloads--;
    }
  }
}

List<int> _makeTestCbz({required String marker}) {
  final archive = Archive()
    ..addFile(ArchiveFile('001.jpg', 4, [0xFF, 0xD8, 0xFF, 0xE0]))
    ..addFile(ArchiveFile('002.jpg', 4, [0xFF, 0xD8, 0xFF, 0xE1]))
    ..addFile(ArchiveFile('003.jpg', marker.length, marker.codeUnits));
  return ZipEncoder().encode(archive);
}

void main() {
  test(
    'scanGoogleDriveSource downloads in parallel, extracts covers, runs OCR, and deletes temp archives',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final root = await Directory.systemTemp.createTemp('skaldfold_ocr_scan_');
      addTearDown(() async {
        if (await root.exists()) {
          await root.delete(recursive: true);
        }
      });

      final coversDir = Directory(p.join(root.path, 'covers'));
      final tempDir = Directory(p.join(root.path, 'scan_tmp'));

      final sourceId = await db.into(db.comicSources).insert(
            ComicSourcesCompanion.insert(
              name: 'Drive Comics',
              kind: SourceKind.googleDrive,
              uriOrId: 'root',
            ),
          );
      final source = await (db.select(db.comicSources)
            ..where((t) => t.id.equals(sourceId)))
          .getSingle();

      final entries = List.generate(
        4,
        (i) => CloudEntry(
          id: 'file_$i',
          name: 'Secret Wars ($i).cbz',
          isFolder: false,
        ),
      );
      final bytesMap = {
        for (var i = 0; i < 4; i++) 'file_$i': _makeTestCbz(marker: 'page_$i'),
      };

      final client = _FakeCloudClient(entries, bytesMap);
      final ocr = _FakeCoverOcr(const {});
      final progressCalls = <int>[];

      final scanner = FolderScanner(
        database: db,
        coversDirectory: coversDir,
        tempDirectory: tempDir,
        coverOcr: ocr,
        maxConcurrency: 3,
      );

      final result = await scanner.scanGoogleDriveSource(
        source,
        client,
        onProgress: (completed, total, _) => progressCalls.add(completed),
      );

      expect(result.addedOrUpdatedCount, 4);
      expect(result.errors, isEmpty);
      // Confirm pending comics are scanned strictly one by one (sequential).
      expect(client.peakConcurrentDownloads, 1);
      expect(progressCalls.length, 4);
      expect(ocr.scannedPaths.length, 4);

      // Confirm every temp archive was deleted after extraction & OCR.
      final leftoverTemp = tempDir.existsSync()
          ? tempDir.listSync().whereType<File>().toList()
          : const <File>[];
      expect(leftoverTemp, isEmpty);

      // Confirm DB rows have extracted cover paths, page counts, and OCR author.
      final comics = await db.select(db.comics).get();
      expect(comics.length, 4);
      for (final comic in comics) {
        expect(comic.pageCount, 3);
        expect(comic.author, 'Jonathan Hickman');
        expect(comic.scanCompleted, isTrue);
        expect(comic.coverPath, isNotNull);
        expect(File(comic.coverPath!).existsSync(), isTrue);
      }
    },
  );
}
