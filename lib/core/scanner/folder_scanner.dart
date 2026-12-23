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

  /// Recursively scans a Google Drive folder using [client]. For every comic
  /// found, downloads it to a temp file in parallel, extracts the cover (first
  /// page / 4-tier selector), page count, and `ComicInfo.xml`, runs on-device
  /// OCR on the cover to infer the author, and deletes the temp archive so it
  /// is reloaded lazily when read.
  Future<ScanResult> scanGoogleDriveSource(
    ComicSource source,
    CloudFolderClient client, {
    DateTime? now,
    ScanProgressCallback? onProgress,
    void Function(int comicId, bool isScanning)? onScanningChanged,
  }) async {
    final timestamp = now ?? DateTime.now().toUtc();
    final seenIds = <String>{};
    final errors = <String>[];
    final comicEntries = <CloudEntry>[];
    var addedOrUpdated = 0;

    final queue = <String>[source.uriOrId];
    final visitedFolders = <String>{};

    while (queue.isNotEmpty) {
      final folderId = queue.removeAt(0);
      if (!visitedFolders.add(folderId)) {
        continue;
      }

      List<CloudEntry> children;
      try {
        children = await client.listChildren(folderId);
      } on Object catch (e) {
        errors.add('Drive folder $folderId: $e');
        continue;
      }

      for (final entry in children) {
        if (entry.isFolder) {
          queue.add(entry.id);
        } else if (isSupportedComicFile(entry.name)) {
          if (seenIds.add(entry.id)) {
            comicEntries.add(entry);
          }
        }
      }
    }

    if (kIsWeb) {
      // Phase 1: Upsert every comic immediately so all titles & SCAN badges
      // appear on Home right away instead of trickling in one by one.
      final queuedEntries = <({CloudEntry entry, int comicId})>[];
      for (final entry in comicEntries) {
        final parsedName = parseComicFilename(entry.name);
        final fallbackTitle = deriveTitleFromFilename(entry.name);
        final comicId = await database.upsertComicFromScan(
          sourceId: source.id,
          relativePathOrId: entry.id,
          title: fallbackTitle,
          issueNumber: parsedName.issueNumber,
          now: timestamp,
        );
        queuedEntries.add((entry: entry, comicId: comicId));
        onScanningChanged?.call(comicId, true);
      }

      // Phase 2: Run 4x parallel cover extraction (4 MB Range fetch first,
      // full-file fallback only if needed) and non-blocking metadata lookup.
      var completed = 0;
      await _runBoundedPool<({CloudEntry entry, int comicId})>(
        queuedEntries,
        concurrency: 4,
        worker: (item) async {
          final entry = item.entry;
          final comicId = item.comicId;
          final parsedName = parseComicFilename(entry.name);
          final fallbackTitle = deriveTitleFromFilename(entry.name);
          String? author;

          Future<void> fetchMetadata() async {
            if (metadataLookup == null) {
              return;
            }
            try {
              final enriched = await metadataLookup!.lookup(parsedName);
              author = enriched?.author;
              if (author != null) {
                await database.upsertComicFromScan(
                  sourceId: source.id,
                  relativePathOrId: entry.id,
                  title: fallbackTitle,
                  author: author,
                  issueNumber: parsedName.issueNumber,
                  now: timestamp,
                );
              }
            } on Object {
              // Best-effort metadata lookup on Web.
            }
          }

          Future<void> fetchCover() async {
            final existing = await (database.select(database.comics)
                  ..where((t) => t.id.equals(comicId)))
                .getSingleOrNull();
            final hasCover =
                existing?.coverPath != null && existing!.coverPath!.isNotEmpty;
            if (hasCover) {
              return;
            }
            Uint8List? bytes = await web_store.readWebArchive(comicId);
            if (bytes != null && bytes.isNotEmpty) {
              await extractAndSaveWebCover(
                db: database,
                sourceId: source.id,
                comicId: comicId,
                relativePathOrId: entry.id,
                fallbackTitle: fallbackTitle,
                bytes: bytes,
                existingAuthor: author ?? existing?.author,
                existingIssueNumber: parsedName.issueNumber,
                now: timestamp,
              );
              return;
            }
            if (client is GoogleDriveFolderClient) {
              // Optimization #1: Fetch only first 4 MB for fast cover extraction.
              bool gotCover = false;
              try {
                final rangeRaw = await client.downloadRange(
                  entry.id,
                  startByte: 0,
                  endByte: 4 * 1024 * 1024 - 1,
                );
                if (rangeRaw.isNotEmpty) {
                  await extractAndSaveWebCover(
                    db: database,
                    sourceId: source.id,
                    comicId: comicId,
                    relativePathOrId: entry.id,
                    fallbackTitle: fallbackTitle,
                    bytes: Uint8List.fromList(rangeRaw),
                    existingAuthor: author ?? existing?.author,
                    existingIssueNumber: parsedName.issueNumber,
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
              if (!gotCover) {
                final fullRaw = await client.downloadBytes(entry.id);
                if (fullRaw.isNotEmpty) {
                  await extractAndSaveWebCover(
                    db: database,
                    sourceId: source.id,
                    comicId: comicId,
                    relativePathOrId: entry.id,
                    fallbackTitle: fallbackTitle,
                    bytes: Uint8List.fromList(fullRaw),
                    existingAuthor: author ?? existing?.author,
                    existingIssueNumber: parsedName.issueNumber,
                    now: timestamp,
                  );
                }
              }
            }
          }

          try {
            await Future.wait([fetchMetadata(), fetchCover()]);
          } on Object {
            // Keep scanning remaining comics even if one cover fails.
          } finally {
            onScanningChanged?.call(comicId, false);
          }
          addedOrUpdated++;
          completed++;
          onProgress?.call(completed, comicEntries.length, fallbackTitle);
        },
      );
    } else {
      final tmpDir = _resolveTempDirectory();
      await tmpDir.create(recursive: true);

      var completed = 0;
      await _runBoundedPool<CloudEntry>(
        comicEntries,
        concurrency: maxConcurrency,
        worker: (entry) async {
          final ext = p.extension(entry.name).toLowerCase();
          final tempFile = File(
            p.join(tmpDir.path, 'scan_${source.id}_${entry.id.hashCode.abs()}$ext'),
          );
          final parsedName = parseComicFilename(entry.name);
          final fallbackTitle = deriveTitleFromFilename(entry.name);

          try {
            await client.downloadFile(entry.id, tempFile);
            await _indexArchiveFile(
              sourceId: source.id,
              relativeKey: entry.id,
              filePath: tempFile.path,
              displayName: entry.name,
              timestamp: timestamp,
            );
            addedOrUpdated++;
          } on Object catch (e) {
            errors.add('${entry.name}: $e');
            // Keep the comic indexed even if download/extraction failed.
            await database.upsertComicFromScan(
              sourceId: source.id,
              relativePathOrId: entry.id,
              title: fallbackTitle,
              issueNumber: parsedName.issueNumber,
              now: timestamp,
            );
            addedOrUpdated++;
          } finally {
            if (await tempFile.exists()) {
              try {
                await tempFile.delete();
              } on Object {
                // Best-effort cleanup of temporary archive.
              }
            }
            completed++;
            onProgress?.call(completed, comicEntries.length, fallbackTitle);
          }
        },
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

    return ScanResult(
      addedOrUpdatedCount: addedOrUpdated,
      markedMissingCount: markedMissing,
      errors: errors,
    );
  }
}
