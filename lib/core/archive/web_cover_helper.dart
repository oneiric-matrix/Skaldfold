import 'dart:convert';
import 'dart:typed_data';

import 'package:skaldfold/core/archive/comic_archive.dart';
import 'package:skaldfold/core/archive/web_cbr_archive_stub.dart'
    if (dart.library.js_interop) 'package:skaldfold/core/archive/web_cbr_archive_web.dart'
    as web_cbr;
import 'package:skaldfold/core/cloud/web_comic_store_stub.dart'
    if (dart.library.js_interop) 'package:skaldfold/core/cloud/web_comic_store_web.dart'
    as web_store;
import 'package:skaldfold/data/db/app_database.dart';

const List<int> _kRar4Magic = [0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x00];
const List<int> _kRar4EndArc = [0xC4, 0x3D, 0x7B, 0x00, 0x40, 0x07, 0x00];
final RegExp _kImageExtRegex =
    RegExp(r'\.(jpe?g|png|webp|gif)$', caseSensitive: false);

int _readU16Le(Uint8List b, int off) => b[off] | (b[off + 1] << 8);

int _readU32Le(Uint8List b, int off) =>
    b[off] | (b[off + 1] << 8) | (b[off + 2] << 16) | (b[off + 3] << 24);

/// For a partial byte-range prefix of a RAR4 `.cbr` archive, slices the buffer
/// right after the first image entry and appends a valid 7-byte RAR4 `ENDARC`
/// block so `unrar.wasm` extracts the cover from a few MB instead of failing
/// with `File read error` and downloading a 400+ MB archive.
///
/// Returns `null` if [bytes] is not RAR4 or does not contain a complete first
/// image entry.
Uint8List? tryTruncateRar4ToFirstImage(Uint8List bytes) {
  if (bytes.length < 32) {
    return null;
  }
  for (var i = 0; i < _kRar4Magic.length; i++) {
    if (bytes[i] != _kRar4Magic[i]) {
      return null;
    }
  }

  var off = _kRar4Magic.length;
  while (off + 7 <= bytes.length) {
    final type = bytes[off + 2];
    final flags = _readU16Le(bytes, off + 3);
    final headSize = _readU16Le(bytes, off + 5);
    if (headSize < 7 || off + headSize > bytes.length) {
      return null;
    }

    if (type == 0x74) {
      // FILE_HEAD
      if (off + 32 > bytes.length) {
        return null;
      }
      final packLow = _readU32Le(bytes, off + 7);
      final nameSize = _readU16Le(bytes, off + 26);
      final isLarge = (flags & 0x0100) != 0;
      if (isLarge) {
        if (off + 36 > bytes.length) {
          return null;
        }
        final highPack = _readU32Le(bytes, off + 32);
        if (highPack > 0) {
          return null;
        }
      }
      final nameOff = off + (isLarge ? 40 : 32);
      if (nameOff + nameSize > bytes.length) {
        return null;
      }
      final name = utf8.decode(
        bytes.sublist(nameOff, nameOff + nameSize),
        allowMalformed: true,
      );
      final isDir = (flags & 0x00E0) == 0x00E0;
      final dataEnd = off + headSize + packLow;
      if (dataEnd > bytes.length) {
        return null;
      }
      if (!isDir && _kImageExtRegex.hasMatch(name)) {
        final out = Uint8List(dataEnd + _kRar4EndArc.length);
        out.setRange(0, dataEnd, bytes);
        out.setRange(dataEnd, dataEnd + _kRar4EndArc.length, _kRar4EndArc);
        return out;
      }
      off = dataEnd;
      continue;
    }

    final hasAddSize = (flags & 0x8000) != 0;
    final addSize = (hasAddSize && off + 11 <= bytes.length)
        ? _readU32Le(bytes, off + 7)
        : 0;
    off += headSize + addSize;
  }

  return null;
}

/// Extracts the first-page cover (and page count / `ComicInfo.xml` metadata)
/// from in-memory archive [bytes], stores the cover in IndexedDB under
/// `-comicId`, and persists `coverPath: 'idb://cover_<id>'` to [db].
///
/// When [isPartialRange] is `true`, attempts [tryTruncateRar4ToFirstImage] for
/// RAR4 archives and preserves `pageCount: 0` so the full page count is filled
/// in when the user opens the comic in the Reader.
Future<void> extractAndSaveWebCover({
  required AppDatabase db,
  required int sourceId,
  required int comicId,
  required String relativePathOrId,
  required String fallbackTitle,
  required Uint8List bytes,
  String? existingAuthor,
  String? existingSeries,
  String? existingIssueNumber,
  bool isPartialRange = false,
  DateTime? now,
}) async {
  final format = detectArchiveFormat(fallbackTitle, headerBytes: bytes);
  final archiveBytes = (isPartialRange && format != ComicArchiveFormat.cbz)
      ? (tryTruncateRar4ToFirstImage(bytes) ?? bytes)
      : bytes;
  final ComicArchive archive = format == ComicArchiveFormat.cbz
      ? MemoryCbzComicArchive(archiveBytes)
      : web_cbr.createWebCbrArchive(archiveBytes);
  try {
    final pages = await archive.sortedPageEntries();
    final info = isPartialRange ? null : await archive.readComicInfo();
    final pageCount = isPartialRange
        ? 0
        : (pages.isNotEmpty ? pages.length : (info?.pageCount ?? 0));

    String? coverPath;
    if (pages.isNotEmpty) {
      final coverBytes = await archive.readEntry(pages.first);
      await web_store.saveWebArchive(-comicId, coverBytes);
      coverPath = 'idb://cover_$comicId';
    }

    await db.upsertComicFromScan(
      sourceId: sourceId,
      relativePathOrId: relativePathOrId,
      title: info?.title ?? fallbackTitle,
      author: info?.author ?? existingAuthor,
      series: info?.series ?? existingSeries,
      issueNumber: info?.number ?? existingIssueNumber,
      pageCount: pageCount,
      coverPath: coverPath,
      now: now,
    );
  } finally {
    await archive.close();
  }
}
