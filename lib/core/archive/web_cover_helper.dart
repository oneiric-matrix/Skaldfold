import 'dart:typed_data';

import 'package:skaldfold/core/archive/comic_archive.dart';
import 'package:skaldfold/core/archive/web_cbr_archive_stub.dart'
    if (dart.library.js_interop) 'package:skaldfold/core/archive/web_cbr_archive_web.dart'
    as web_cbr;
import 'package:skaldfold/core/cloud/web_comic_store_stub.dart'
    if (dart.library.js_interop) 'package:skaldfold/core/cloud/web_comic_store_web.dart'
    as web_store;
import 'package:skaldfold/data/db/app_database.dart';

/// Extracts the first-page cover (and page count / `ComicInfo.xml` metadata)
/// from in-memory archive [bytes], stores the cover in IndexedDB under
/// `-comicId`, and persists `coverPath: 'idb://cover_<id>'` to [db].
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
  DateTime? now,
}) async {
  final format = detectArchiveFormat(fallbackTitle, headerBytes: bytes);
  final ComicArchive archive = format == ComicArchiveFormat.cbz
      ? MemoryCbzComicArchive(bytes)
      : web_cbr.createWebCbrArchive(bytes);
  try {
    final pages = await archive.sortedPageEntries();
    final info = await archive.readComicInfo();
    final pageCount = info?.pageCount ?? pages.length;
    final effectiveCount = pages.isNotEmpty ? pages.length : pageCount;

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
      pageCount: effectiveCount,
      coverPath: coverPath,
      now: now,
    );
  } finally {
    await archive.close();
  }
}
