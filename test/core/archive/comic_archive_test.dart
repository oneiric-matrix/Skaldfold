import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:skaldfold/core/archive/comic_archive.dart';

class _FakeRarBackend implements RarBackend {
  _FakeRarBackend(this.files);

  final Map<String, Uint8List> files;
  bool closed = false;

  @override
  Future<List<String>> listEntries(String filePath) async =>
      files.keys.toList();

  @override
  Future<Uint8List> readEntry(String filePath, String entryName) async {
    final bytes = files[entryName];
    if (bytes == null) {
      throw ComicArchiveException('Missing entry: $entryName');
    }
    return bytes;
  }

  @override
  Future<void> close() async {
    closed = true;
  }
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('skaldfold_archive_test_');
  });

  tearDown(() async {
    await tempDir.delete(recursive: true);
  });

  test('detectArchiveFormat detects ZIP, RAR4, RAR5 magic bytes and extensions',
      () {
    expect(
      detectArchiveFormat('x.bin', headerBytes: [0x50, 0x4B, 0x03, 0x04]),
      ComicArchiveFormat.cbz,
    );
    expect(
      detectArchiveFormat(
        'x.bin',
        headerBytes: [0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x00],
      ),
      ComicArchiveFormat.cbrRar4,
    );
    expect(
      detectArchiveFormat(
        'x.bin',
        headerBytes: [0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x01, 0x00],
      ),
      ComicArchiveFormat.cbrRar5,
    );
    expect(detectArchiveFormat('issue.cbz'), ComicArchiveFormat.cbz);
    expect(detectArchiveFormat('issue.zip'), ComicArchiveFormat.cbz);
    expect(detectArchiveFormat('issue.cbr'), ComicArchiveFormat.cbrRar5);
    expect(detectArchiveFormat('issue.rar'), ComicArchiveFormat.cbrRar5);
    expect(
      () => detectArchiveFormat('issue.pdf'),
      throwsA(isA<ComicArchiveException>()),
    );
  });

  test('CbzComicArchive reads pages, ComicInfo.xml, and cover bytes', () async {
    final archive = Archive()
      ..addFile(ArchiveFile.bytes('page2.jpg', [2, 2]))
      ..addFile(ArchiveFile.bytes('page10.jpg', [10, 10]))
      ..addFile(ArchiveFile.bytes('cover_front.jpg', [9, 9]))
      ..addFile(
        ArchiveFile.string(
          'ComicInfo.xml',
          '<ComicInfo><Title>Skald #1</Title><Writer>Eirik</Writer>'
              '<Pages><Page Image="1" Type="FrontCover" /></Pages></ComicInfo>',
        ),
      );

    final cbzPath = p.join(tempDir.path, 'skald1.cbz');
    await File(cbzPath).writeAsBytes(ZipEncoder().encode(archive));

    final reader = await openComicArchive(cbzPath);
    try {
      expect(reader, isA<CbzComicArchive>());
      expect(
        await reader.sortedPageEntries(),
        ['cover_front.jpg', 'page2.jpg', 'page10.jpg'],
      );
      final info = await reader.readComicInfo();
      expect(info?.title, 'Skald #1');
      expect(info?.author, 'Eirik');
      // Index 1 in sortedPageEntries is page2.jpg ([2, 2]).
      expect(await reader.readCoverBytes(comicInfo: info), Uint8List.fromList([2, 2]));
      expect(
        () => reader.readEntry('nonexistent.jpg'),
        throwsA(isA<ComicArchiveException>()),
      );
    } finally {
      await reader.close();
    }
  });

  test('CbzComicArchive throws on missing file and returns null cover if empty',
      () async {
    final missing = CbzComicArchive(p.join(tempDir.path, 'missing.cbz'));
    await expectLater(
      missing.listEntries(),
      throwsA(isA<ComicArchiveException>()),
    );

    final emptyPath = p.join(tempDir.path, 'empty.cbz');
    await File(emptyPath).writeAsBytes(ZipEncoder().encode(Archive()));
    final emptyArchive = CbzComicArchive(emptyPath);
    expect(await emptyArchive.readComicInfo(), isNull);
    expect(await emptyArchive.readCoverBytes(), isNull);
    await emptyArchive.close();
  });

  test('CbrComicArchive delegates to RarBackend and default throws clearly',
      () async {
    final cbrPath = p.join(tempDir.path, 'issue.cbr');
    await File(cbrPath).writeAsBytes([0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x01, 0x00]);

    final fake = _FakeRarBackend({
      'page1.jpg': Uint8List.fromList([1]),
      'ComicInfo.xml': Uint8List.fromList(
        utf8.encode('<ComicInfo><Title>RAR5 Issue</Title></ComicInfo>'),
      ),
    });

    final reader = await openComicArchive(cbrPath, rarBackend: fake);
    expect(reader, isA<CbrComicArchive>());
    expect((await reader.readComicInfo())?.title, 'RAR5 Issue');
    expect(await reader.readCoverBytes(), Uint8List.fromList([1]));
    await reader.close();
    expect(fake.closed, isTrue);

    const stub = UnimplementedRarBackend();
    await expectLater(
      stub.listEntries(cbrPath),
      throwsA(isA<ComicArchiveException>()),
    );
    await expectLater(
      stub.readEntry(cbrPath, 'a.jpg'),
      throwsA(isA<ComicArchiveException>()),
    );
    await stub.close();
  });
}
