import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:skaldfold/core/archive/comic_archive.dart';
import 'package:skaldfold/core/archive/web_cover_helper.dart';
import 'package:skaldfold/core/cloud/cloud_source.dart';
import 'package:skaldfold/core/cloud/google_drive_client.dart';
import 'package:skaldfold/core/cloud/web_comic_store_stub.dart'
    if (dart.library.js_interop) 'package:skaldfold/core/cloud/web_comic_store_web.dart'
    as web_store;
import 'package:skaldfold/core/metadata/cover_ocr.dart';
import 'package:skaldfold/core/metadata/filename_parser.dart';
import 'package:skaldfold/core/metadata/metadata_lookup.dart';
import 'package:skaldfold/data/db/app_database.dart';

/// Supported comic archive extensions scanned from linked folders.
const Set<String> kComicExtensions = {'.cbr', '.cbz'};

/// Returns `true` when [filePath] ends with a supported comic extension.
bool isSupportedComicFile(String filePath) {
  return kComicExtensions.contains(p.extension(filePath).toLowerCase());
}

/// Derives a readable fallback comic title from its filename.
String deriveTitleFromFilename(String filePath) {
  final base = p.basenameWithoutExtension(filePath);
  final spaced = base.replaceAll(RegExp(r'[_-]+'), ' ').trim();
  return spaced.replaceAll(RegExp(r'\s+'), ' ');
}

/// Callback invoked as comics finish scanning (`completed` of `total`).
typedef ScanProgressCallback = void Function(
  int completed,
  int total,
  String currentTitle,
);

/// Summary returned after rescanning a comic source folder.
class ScanResult {
  const ScanResult({
    required this.addedOrUpdatedCount,
    required this.markedMissingCount,
    this.errors = const [],
  });

  final int addedOrUpdatedCount;
  final int markedMissingCount;
  final List<String> errors;
}

/// Runs [worker] over [items] using at most [concurrency] simultaneous tasks.
Future<void> _runBoundedPool<T>(
  List<T> items, {
  required int concurrency,
  required Future<void> Function(T item) worker,
}) async {
  if (items.isEmpty) {
    return;
  }
  final workerCount = concurrency < 1
      ? 1
      : (concurrency > items.length ? items.length : concurrency);
  var nextIndex = 0;

  Future<void> runWorker() async {
    while (true) {
      final index = nextIndex;
      if (index >= items.length) {
        return;
      }
      nextIndex = index + 1;
      await worker(items[index]);
    }
  }

  await Future.wait(List.generate(workerCount, (_) => runWorker()));
}

/// Scans linked folders for `.cbr`/`.cbz` archives, updates [AppDatabase],
/// caches extracted cover bytes, runs on-device OCR on covers to extract
/// author credits, and marks missing comics non-destructively.
///
/// For cloud sources (Google Drive), each comic is downloaded to a temporary
/// file in parallel, its cover and metadata are extracted and OCR'd, and the
/// temporary archive is deleted immediately so it is reloaded on demand when
/// the user opens it in the Reader.
class FolderScanner {
  FolderScanner({
    required this.database,
    this.coversDirectory,
    this.tempDirectory,
    this.rarBackend,
    this.coverOcr,
    this.metadataLookup,
    this.maxConcurrency = 3,
    http.Client? httpClient,
  }) : _httpClient = httpClient;

  final AppDatabase database;
  final Directory? coversDirectory;
  final Directory? tempDirectory;
  final RarBackend? rarBackend;
  final CoverTextRecognizer? coverOcr;
  final ComicMetadataLookup? metadataLookup;
  final int maxConcurrency;
  final http.Client? _httpClient;

  Directory _resolveTempDirectory() {
    if (tempDirectory != null) {
      return tempDirectory!;
    }
    if (coversDirectory != null) {
      return Directory(p.join(coversDirectory!.parent.path, 'scan_tmp'));
    }
    return Directory(p.join(Directory.systemTemp.path, 'skaldfold_scan_tmp'));
  }

  Future<String?> _writeCoverBytes({
    required int sourceId,
    required String key,
    required Uint8List bytes,
  }) async {
    if (coversDirectory == null || bytes.isEmpty) {
      return null;
    }
    await coversDirectory!.create(recursive: true);
    final safeName = '${sourceId}_${key.hashCode.abs()}.img';
    final coverFile = File(p.join(coversDirectory!.path, safeName));
    await coverFile.writeAsBytes(bytes);
    return coverFile.path;
  }

  Future<String?> _downloadCoverUrl({
    required int sourceId,
    required String key,
    required String? coverUrl,
  }) async {
    if (coversDirectory == null || coverUrl == null || coverUrl.isEmpty) {
      return null;
    }
    try {
      final client = _httpClient ?? http.Client();
      final response = await client.get(Uri.parse(coverUrl));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return null;
      }
      return _writeCoverBytes(
        sourceId: sourceId,
        key: key,
        bytes: response.bodyBytes,
      );
    } on Object {
      return null;
    }
  }

  Future<String?> _runOcrAuthor({
    required String? coverPath,
    required String title,
  }) async {
    if (coverPath == null || coverOcr == null) {
      return null;
    }
    try {
      final lines = await coverOcr!.recognizeText(coverPath);
      return extractAuthorFromOcrLines(lines, comicTitle: title);
    } on Object {
      return null;
    }
  }

  Future<void> _indexArchiveFile({
    required int sourceId,
    required String relativeKey,
    required String filePath,
    required String displayName,
    required DateTime timestamp,
  }) async {
    final parsedName = parseComicFilename(displayName);
    final archive = await openComicArchive(
      filePath,
      rarBackend: rarBackend,
    );
    try {
      final info = await archive.readComicInfo();
      final pages = await archive.sortedPageEntries();
      final title = info?.title ?? deriveTitleFromFilename(displayName);
      var author = info?.author;
      final pageCount = info?.pageCount ?? pages.length;

      String? coverPath;
      if (coversDirectory != null) {
        final coverBytes = await archive.readCoverBytes(comicInfo: info);
        if (coverBytes != null) {
          coverPath = await _writeCoverBytes(
            sourceId: sourceId,
            key: relativeKey,
            bytes: coverBytes,
          );
        }
      }

      if (author == null && coverPath != null) {
        author = await _runOcrAuthor(coverPath: coverPath, title: title);
      }

      if (author == null && metadataLookup != null) {
        final enriched = await metadataLookup!.lookup(parsedName);
        author = enriched?.author;
        coverPath ??= await _downloadCoverUrl(
          sourceId: sourceId,
          key: relativeKey,
          coverUrl: enriched?.coverUrl,
        );
      }

      await database.upsertComicFromScan(
        sourceId: sourceId,
        relativePathOrId: relativeKey,
        title: title,
        author: author,
        series: info?.series,
        issueNumber: info?.number ?? parsedName.issueNumber,
        pageCount: pageCount,
        coverPath: coverPath,
        scanCompleted: true,
        now: timestamp,
      );
    } finally {
      await archive.close();
    }
  }

  /// Scans all files inside [source.uriOrId] for a [SourceKind.local] source
  /// in parallel. Never deletes local source files.
  Future<ScanResult> scanLocalSource(
    ComicSource source, {
    DateTime? now,
    ScanProgressCallback? onProgress,
  }) async {
    final timestamp = now ?? DateTime.now().toUtc();
    final rootDir = Directory(source.uriOrId);
    final seenKeys = <String>{};
    final errors = <String>[];
    final files = <File>[];
    var addedOrUpdated = 0;

    if (await rootDir.exists()) {
      final entities = await rootDir.list(recursive: true).toList();
      for (final entity in entities) {
        if (entity is File && isSupportedComicFile(entity.path)) {
          files.add(entity);
        }
      }
    }

    var completed = 0;
    await _runBoundedPool<File>(
      files,
      concurrency: maxConcurrency,
      worker: (entity) async {
        final relativeKey =
            p.relative(entity.path, from: rootDir.path).replaceAll('\\', '/');
        seenKeys.add(relativeKey);
        final displayName = p.basename(entity.path);

        try {
          await _indexArchiveFile(
            sourceId: source.id,
            relativeKey: relativeKey,
            filePath: entity.path,
            displayName: displayName,
            timestamp: timestamp,
          );
          addedOrUpdated++;
        } on Object catch (e) {
          errors.add('$relativeKey: $e');
        } finally {
          completed++;
          onProgress?.call(
            completed,
            files.length,
            deriveTitleFromFilename(displayName),
          );
        }
      },
    );

    final markedMissing = await database.markMissingComicsForSource(
      sourceId: source.id,
      seenKeys: seenKeys,
      now: timestamp,
    );

    await (database.update(database.comicSources)
          ..where((t) => t.id.equals(source.id)))
        .write(
      ComicSourcesCompanion(lastScannedAt: Value(timestamp)),
    );

    return ScanResult(
      addedOrUpdatedCount: addedOrUpdated,
      markedMissingCount: markedMissing,
      errors: errors,
    );
  }

  /// Counts supported `.cbr`/`.cbz` files recursively across [source] and its
  /// sub-folders without modifying the database.
  Future<int> countGoogleDriveComics(
    ComicSource source,
    CloudFolderClient client, {
    bool Function()? isOnline,
  }) async {
    final online = isOnline ?? () => true;
    if (!online()) {
      return 0;
    }
    final seenIds = <String>{};
    final queue = <String>[source.uriOrId];
    final visitedFolders = <String>{};

    while (queue.isNotEmpty) {
      if (!online()) {
        return 0;
      }
      final folderId = queue.removeAt(0);
      if (!visitedFolders.add(folderId)) {
        continue;
      }
      List<CloudEntry> children;
      try {
        children = await client.listChildren(folderId);
      } on Object {
        if (!online()) {
          return 0;
        }
        continue;
      }
      for (final entry in children) {
        if (entry.isFolder) {
          queue.add(entry.id);
        } else if (isSupportedComicFile(entry.name)) {
          seenIds.add(entry.id);
        }
      }
    }
    return seenIds.length;
  }

  /// Phase 1 (reconcile): lists every comic across [source] and all its
  /// sub-folders, inserts newly discovered comics as pending scan
  /// (`scanCompleted = false`), leaves existing present comics untouched
  /// (only clearing `isMissing` if previously missing), and immediately greys
  /// out comics no longer in the folder that are not downloaded.
  ///
  /// Returns `(newCount, markedMissingCount, errors, entryNamesById)`.
  Future<
      ({
        int addedCount,
        int markedMissingCount,
        List<String> errors,
        Map<String, String> entryNamesById,
      })> reconcileGoogleDriveSource(
    ComicSource source,
    CloudFolderClient client, {
    DateTime? now,
    bool Function()? isOnline,
  }) async {
    final online = isOnline ?? () => true;
    if (!online()) {
      return (
        addedCount: 0,
        markedMissingCount: 0,
        errors: const <String>[],
        entryNamesById: const <String, String>{},
      );
    }
    final timestamp = now ?? DateTime.now().toUtc();
    final seenIds = <String>{};
    final errors = <String>[];
    final comicEntries = <CloudEntry>[];
    final entryNamesById = <String, String>{};

    final queue = <String>[source.uriOrId];
    final visitedFolders = <String>{};

    while (queue.isNotEmpty) {
      if (!online()) {
        return (
          addedCount: 0,
          markedMissingCount: 0,
          errors: const <String>[],
          entryNamesById: const <String, String>{},
        );
      }
      final folderId = queue.removeAt(0);
      if (!visitedFolders.add(folderId)) {
        continue;
      }

      List<CloudEntry> children;
      try {
        children = await client.listChildren(folderId);
      } on Object catch (e) {
        if (!online()) {
          return (
            addedCount: 0,
            markedMissingCount: 0,
            errors: const <String>[],
            entryNamesById: const <String, String>{},
          );
        }
        errors.add('Drive folder $folderId: $e');
        continue;
      }

      for (final entry in children) {
        if (entry.isFolder) {
          queue.add(entry.id);
        } else if (isSupportedComicFile(entry.name)) {
          if (seenIds.add(entry.id)) {
            comicEntries.add(entry);
            entryNamesById[entry.id] = entry.name;
          }
        }
      }
    }

    if (!online()) {
      return (
        addedCount: 0,
        markedMissingCount: 0,
        errors: const <String>[],
        entryNamesById: const <String, String>{},
      );
    }

    final existingRows = await (database.select(database.comics)
          ..where((t) => t.sourceId.equals(source.id)))
        .get();
    final existingByKey = {
      for (final row in existingRows) row.relativePathOrId: row,
    };

    var addedCount = 0;
    for (final entry in comicEntries) {
      if (!online()) {
        return (
          addedCount: addedCount,
          markedMissingCount: 0,
          errors: const <String>[],
          entryNamesById: entryNamesById,
        );
      }
      final existing = existingByKey[entry.id];
      if (existing == null) {
        final parsedName = parseComicFilename(entry.name);
        final fallbackTitle = deriveTitleFromFilename(entry.name);
        await database.upsertComicFromScan(
          sourceId: source.id,
          relativePathOrId: entry.id,
          title: fallbackTitle,
          issueNumber: parsedName.issueNumber,
          scanCompleted: false,
          now: timestamp,
        );
        addedCount++;
      } else if (existing.isMissing) {
        // Restore visibility if the comic reappeared in the folder without
        // touching its metadata or scanCompleted flag.
        await (database.update(database.comics)
              ..where((t) => t.id.equals(existing.id)))
            .write(
          ComicsCompanion(
            isMissing: const Value(false),
            updatedAt: Value(timestamp),
          ),
        );
      }
    }

    if (!online()) {
      return (
        addedCount: addedCount,
        markedMissingCount: 0,
        errors: const <String>[],
        entryNamesById: entryNamesById,
      );
    }

    final markedMissing = errors.isNotEmpty && seenIds.isEmpty
        ? 0
        : await database.markMissingComicsForSource(
            sourceId: source.id,
            seenKeys: seenIds,
            now: timestamp,
          );

    await (database.update(database.comicSources)
          ..where((t) => t.id.equals(source.id)))
        .write(
      ComicSourcesCompanion(lastScannedAt: Value(timestamp)),
    );

    return (
      addedCount: addedCount,
      markedMissingCount: markedMissing,
      errors: errors,
      entryNamesById: entryNamesById,
    );
  }

  /// Phase 2 (sequential scan): scans every non-missing comic belonging to
  /// [source] whose `scanCompleted` flag is `false`, **one by one**, fetching
  /// cover and metadata, and marks `scanCompleted = true` once each item
  /// finishes.
  Future<({int scannedCount, List<String> errors})>
      scanPendingGoogleDriveComics(
    ComicSource source,
    CloudFolderClient client, {
    Map<String, String> entryNamesById = const {},
    DateTime? now,
    ScanProgressCallback? onProgress,
    void Function(int comicId, bool isScanning)? onScanningChanged,
    void Function(int comicId, String? stage)? onScanStageChanged,
    bool Function()? isOnline,
    bool Function(int comicId)? shouldSkipComic,
  }) async {
    final online = isOnline ?? () => true;
    final skip = shouldSkipComic ?? (_) => false;
    final errors = <String>[];
    if (!online()) {
      return (scannedCount: 0, errors: errors);
    }
    final timestamp = now ?? DateTime.now().toUtc();
    final pending = await (database.select(database.comics)
          ..where(
            (t) =>
                t.sourceId.equals(source.id) &
                t.scanCompleted.equals(false) &
                t.isMissing.equals(false),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.id)]))
        .get();

    if (pending.isEmpty) {
      return (scannedCount: 0, errors: errors);
    }

    if (kIsWeb) {
      var completed = 0;
      for (final comic in pending) {
        if (!online()) {
          break;
        }
        final comicId = comic.id;
        if (skip(comicId)) {
          continue;
        }
        final displayName =
            entryNamesById[comic.relativePathOrId] ?? comic.title;
        final parsedName = parseComicFilename(displayName);
        final fallbackTitle = comic.title;
        onScanningChanged?.call(comicId, true);

        try {
          String? author = comic.author;
          final hasCover =
              comic.coverPath != null && comic.coverPath!.isNotEmpty;

          if (!hasCover) {
            onScanStageChanged?.call(comicId, 'COVER');
            final headBytes = await web_store.readWebArchiveHead(
              comicId,
              4 * 1024 * 1024,
            );
            if (!online() || skip(comicId)) {
              continue;
            }
            if (headBytes != null && headBytes.isNotEmpty) {
              onScanStageChanged?.call(comicId, 'EXTRACT');
              final miniRar = tryTruncateRar4ToFirstImage(headBytes);
              if (miniRar != null) {
                await extractAndSaveWebCover(
                  db: database,
                  sourceId: source.id,
                  comicId: comicId,
                  relativePathOrId: comic.relativePathOrId,
                  fallbackTitle: fallbackTitle,
                  bytes: miniRar,
                  existingAuthor: author,
                  existingIssueNumber:
                      comic.issueNumber ?? parsedName.issueNumber,
                  isPartialRange: true,
                  now: timestamp,
                );
              } else if (headBytes.length < 4 * 1024 * 1024) {
                // Full archive fits inside the 4 MB head read.
                await extractAndSaveWebCover(
                  db: database,
                  sourceId: source.id,
                  comicId: comicId,
                  relativePathOrId: comic.relativePathOrId,
                  fallbackTitle: fallbackTitle,
                  bytes: headBytes,
                  existingAuthor: author,
                  existingIssueNumber:
                      comic.issueNumber ?? parsedName.issueNumber,
                  now: timestamp,
                );
              }
            } else if (client is GoogleDriveFolderClient) {
              bool gotCover = false;
              try {
                final rangeRaw = await client.downloadRange(
                  comic.relativePathOrId,
                  startByte: 0,
                  endByte: 4 * 1024 * 1024 - 1,
                );
                if (!online() || skip(comicId)) {
                  continue;
                }
                if (rangeRaw.isNotEmpty) {
                  onScanStageChanged?.call(comicId, 'EXTRACT');
                  await extractAndSaveWebCover(
                    db: database,
                    sourceId: source.id,
                    comicId: comicId,
                    relativePathOrId: comic.relativePathOrId,
                    fallbackTitle: fallbackTitle,
                    bytes: Uint8List.fromList(rangeRaw),
                    existingAuthor: author,
                    existingIssueNumber:
                        comic.issueNumber ?? parsedName.issueNumber,
                    isPartialRange: true,
                    now: timestamp,
                  );
                  final updated = await (database.select(database.comics)
                        ..where((t) => t.id.equals(comicId)))
                      .getSingleOrNull();
                  gotCover = updated?.coverPath != null &&
                      updated!.coverPath!.isNotEmpty;
                }
              } on Object {
                gotCover = false;
              }
              if (!gotCover && online() && !skip(comicId)) {
                onScanStageChanged?.call(comicId, 'COVER');
                // Avoid downloading huge archives (e.g. 400+ MB) into iPad
                // Safari RAM just to extract a cover during background scan.
                final rangeFallback = await client.downloadBytes(
                  comic.relativePathOrId,
                  maxBytes: 60 * 1024 * 1024,
                );
                if (!online() || skip(comicId)) {
                  continue;
                }
                if (rangeFallback != null && rangeFallback.isNotEmpty) {
                  onScanStageChanged?.call(comicId, 'EXTRACT');
                  await extractAndSaveWebCover(
                    db: database,
                    sourceId: source.id,
                    comicId: comicId,
                    relativePathOrId: comic.relativePathOrId,
                    fallbackTitle: fallbackTitle,
                    bytes: Uint8List.fromList(rangeFallback),
                    existingAuthor: author,
                    existingIssueNumber:
                        comic.issueNumber ?? parsedName.issueNumber,
                    now: timestamp,
                  );
                }
              }
            }
          }

          if (!online() || skip(comicId)) {
            continue;
          }

          final current = await (database.select(database.comics)
                ..where((t) => t.id.equals(comicId)))
              .getSingleOrNull();
          author = current?.author ?? author;
          if (author == null && metadataLookup != null) {
            onScanStageChanged?.call(comicId, 'META');
            try {
              final enriched = await metadataLookup!.lookup(parsedName);
              if (!online() || skip(comicId)) {
                continue;
              }
              if (enriched?.author != null) {
                await database.upsertComicFromScan(
                  sourceId: source.id,
                  relativePathOrId: comic.relativePathOrId,
                  title: current?.title ?? fallbackTitle,
                  author: enriched!.author,
                  issueNumber:
                      current?.issueNumber ?? parsedName.issueNumber,
                  now: timestamp,
                );
              }
            } on Object {
              // Best-effort metadata lookup on Web.
            }
          }
        } on Object catch (e) {
          if (online()) {
            errors.add('$displayName: $e');
          }
        } finally {
          if (online() && !skip(comicId)) {
            await database.markComicScanCompleted(comicId, now: timestamp);
            completed++;
            onProgress?.call(completed, pending.length, fallbackTitle);
          }
          onScanStageChanged?.call(comicId, null);
          onScanningChanged?.call(comicId, false);
        }
      }
      return (scannedCount: completed, errors: errors);
    } else {
      final tmpDir = _resolveTempDirectory();
      await tmpDir.create(recursive: true);

      var completed = 0;
      for (final comic in pending) {
        if (!online()) {
          break;
        }
        if (skip(comic.id)) {
          continue;
        }
        final displayName =
            entryNamesById[comic.relativePathOrId] ?? '${comic.title}.cbr';
        final ext = p.extension(displayName).toLowerCase();
        final tempFile = File(
          p.join(
            tmpDir.path,
            'scan_${source.id}_${comic.relativePathOrId.hashCode.abs()}$ext',
          ),
        );
        onScanningChanged?.call(comic.id, true);
        onScanStageChanged?.call(comic.id, 'COVER');
        try {
          await client.downloadFile(comic.relativePathOrId, tempFile);
          if (!online() || skip(comic.id)) {
            continue;
          }
          onScanStageChanged?.call(comic.id, 'EXTRACT');
          await _indexArchiveFile(
            sourceId: source.id,
            relativeKey: comic.relativePathOrId,
            filePath: tempFile.path,
            displayName: displayName,
            timestamp: timestamp,
          );
          completed++;
          onProgress?.call(completed, pending.length, comic.title);
        } on Object catch (e) {
          if (online()) {
            errors.add('$displayName: $e');
            await database.markComicScanCompleted(comic.id, now: timestamp);
            completed++;
            onProgress?.call(completed, pending.length, comic.title);
          }
        } finally {
          if (await tempFile.exists()) {
            try {
              await tempFile.delete();
            } on Object {
              // Best-effort cleanup of temporary archive.
            }
          }
          onScanStageChanged?.call(comic.id, null);
          onScanningChanged?.call(comic.id, false);
        }
      }
      return (scannedCount: completed, errors: errors);
    }
  }

  /// Recursively scans a Google Drive folder using [client]: first reconciles
  /// all folders & sub-folders (adding new comics with `scanCompleted = false`,
  /// leaving existing present comics untouched, and greying out missing
  /// non-downloaded comics), then scans every pending comic one by one for
  /// metadata and cover.
  Future<ScanResult> scanGoogleDriveSource(
    ComicSource source,
    CloudFolderClient client, {
    DateTime? now,
    ScanProgressCallback? onProgress,
    void Function(int comicId, bool isScanning)? onScanningChanged,
  }) async {
    final timestamp = now ?? DateTime.now().toUtc();
    final reconciled = await reconcileGoogleDriveSource(
      source,
      client,
      now: timestamp,
    );
    final pendingResult = await scanPendingGoogleDriveComics(
      source,
      client,
      entryNamesById: reconciled.entryNamesById,
      now: timestamp,
      onProgress: onProgress,
      onScanningChanged: onScanningChanged,
    );
    return ScanResult(
      addedOrUpdatedCount: pendingResult.scannedCount >= reconciled.addedCount
          ? pendingResult.scannedCount
          : reconciled.addedCount,
      markedMissingCount: reconciled.markedMissingCount,
      errors: [...reconciled.errors, ...pendingResult.errors],
    );
  }
}
