import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:skaldfold/core/archive/comic_archive.dart';
import 'package:skaldfold/core/cloud/cloud_source.dart';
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

/// Scans linked folders for `.cbr`/`.cbz` archives, updates [AppDatabase],
/// caches extracted cover bytes, and marks missing comics non-destructively.
class FolderScanner {
  FolderScanner({
    required this.database,
    this.coversDirectory,
    this.rarBackend,
  });

  final AppDatabase database;
  final Directory? coversDirectory;
  final RarBackend? rarBackend;

  /// Scans all files inside [source.uriOrId] for a [SourceKind.local] source.
  Future<ScanResult> scanLocalSource(
    ComicSource source, {
    DateTime? now,
  }) async {
    final timestamp = now ?? DateTime.now().toUtc();
    final rootDir = Directory(source.uriOrId);
    final seenKeys = <String>{};
    final errors = <String>[];
    var addedOrUpdated = 0;

    if (await rootDir.exists()) {
      final entities = await rootDir.list(recursive: true).toList();
      for (final entity in entities) {
        if (entity is! File || !isSupportedComicFile(entity.path)) {
          continue;
        }
        final relativeKey =
            p.relative(entity.path, from: rootDir.path).replaceAll('\\', '/');
        seenKeys.add(relativeKey);

        try {
          final archive = await openComicArchive(
            entity.path,
            rarBackend: rarBackend,
          );
          try {
            final info = await archive.readComicInfo();
            final pages = await archive.sortedPageEntries();
            final title = info?.title ?? deriveTitleFromFilename(entity.path);
            final pageCount = info?.pageCount ?? pages.length;

            String? coverPath;
            if (coversDirectory != null) {
              final coverBytes = await archive.readCoverBytes(comicInfo: info);
              if (coverBytes != null) {
                await coversDirectory!.create(recursive: true);
                final safeName =
                    '${source.id}_${relativeKey.hashCode.abs()}.img';
                final coverFile = File(p.join(coversDirectory!.path, safeName));
                await coverFile.writeAsBytes(coverBytes);
                coverPath = coverFile.path;
              }
            }

            await database.upsertComicFromScan(
              sourceId: source.id,
              relativePathOrId: relativeKey,
              title: title,
              author: info?.author,
              series: info?.series,
              issueNumber: info?.number,
              pageCount: pageCount,
              coverPath: coverPath,
              now: timestamp,
            );
            addedOrUpdated++;
          } finally {
            await archive.close();
          }
        } on Object catch (e) {
          errors.add('$relativeKey: $e');
        }
      }
    }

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

  /// Recursively scans a Google Drive folder using [client], indexing all
  /// `.cbr` and `.cbz` entries without downloading full archives upfront.
  Future<ScanResult> scanGoogleDriveSource(
    ComicSource source,
    CloudFolderClient client, {
    DateTime? now,
  }) async {
    final timestamp = now ?? DateTime.now().toUtc();
    final seenIds = <String>{};
    final errors = <String>[];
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
          continue;
        }
        if (!isSupportedComicFile(entry.name)) {
          continue;
        }
        seenIds.add(entry.id);
        await database.upsertComicFromScan(
          sourceId: source.id,
          relativePathOrId: entry.id,
          title: deriveTitleFromFilename(entry.name),
          now: timestamp,
        );
        addedOrUpdated++;
      }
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
