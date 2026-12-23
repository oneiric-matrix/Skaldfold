import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:skaldfold/core/scanner/folder_scanner.dart';
import 'package:skaldfold/data/db/app_database.dart';

/// Represents a folder or comic file entry inside Google Drive or iCloud.
class CloudEntry {
  const CloudEntry({
    required this.id,
    required this.name,
    required this.isFolder,
    this.sizeBytes = 0,
    this.mimeType,
  });

  final String id;
  final String name;
  final bool isFolder;
  final int sizeBytes;
  final String? mimeType;
}

/// Abstract client for browsing and lazily downloading comics from a cloud
/// provider (Google Drive API v3 or iCloud Drive / Files picker).
abstract class CloudFolderClient {
  Future<List<CloudEntry>> listChildren(String folderId);
  Future<File> downloadFile(String fileId, File destination);
}

/// Filters cloud folder entries to navigable folders and `.cbr`/`.cbz` files.
List<CloudEntry> filterComicCloudEntries(Iterable<CloudEntry> entries) {
  return entries
      .where((entry) => entry.isFolder || isSupportedComicFile(entry.name))
      .toList();
}

/// Manages lazy downloads into the app's data folder and enforces LRU eviction
/// when total cached size exceeds the configured limit (2 GB default).
class LruCacheManager {
  LruCacheManager({
    required this.database,
    required this.cacheDirectory,
  });

  final AppDatabase database;
  final Directory cacheDirectory;

  /// Returns the cached local file for [comicId] if present on disk, or lazily
  /// downloads it via [client] on first open and enforces [limitBytes].
  Future<File> fetchOrGetCached({
    required int comicId,
    required String remoteFileId,
    required String fileExtension,
    required CloudFolderClient client,
    int limitBytes = kDefaultLruCacheLimitBytes,
    DateTime? now,
  }) async {
    final timestamp = now ?? DateTime.now().toUtc();
    final existing = await (database.select(database.cachedFiles)
          ..where((t) => t.comicId.equals(comicId)))
        .getSingleOrNull();

    if (existing != null) {
      final cachedFile = File(existing.localPath);
      if (await cachedFile.exists()) {
        await (database.update(database.cachedFiles)
              ..where((t) => t.comicId.equals(comicId)))
            .write(CachedFilesCompanion(lastOpenedAt: Value(timestamp)));
        return cachedFile;
      }
    }

    await cacheDirectory.create(recursive: true);
    final normalizedExt =
        fileExtension.startsWith('.') ? fileExtension : '.$fileExtension';
    final destination = File(
      p.join(cacheDirectory.path, 'comic_$comicId$normalizedExt'),
    );
    final downloaded = await client.downloadFile(remoteFileId, destination);
    final sizeBytes = await downloaded.length();

    await database.into(database.cachedFiles).insertOnConflictUpdate(
          CachedFilesCompanion.insert(
            comicId: Value(comicId),
            localPath: downloaded.path,
            sizeBytes: sizeBytes,
            lastOpenedAt: Value(timestamp),
          ),
        );

    await evictIfNeeded(limitBytes: limitBytes);
    return downloaded;
  }

  /// Evicts least-recently-read cached files until total size fits within
  /// [limitBytes], returning the number of evicted archives.
  Future<int> evictIfNeeded({
    int limitBytes = kDefaultLruCacheLimitBytes,
  }) async {
    final candidates =
        await database.selectLruEvictionCandidates(limitBytes: limitBytes);
    for (final candidate in candidates) {
      final file = File(candidate.localPath);
      if (await file.exists()) {
        await file.delete();
      }
      await (database.delete(database.cachedFiles)
            ..where((t) => t.comicId.equals(candidate.comicId)))
          .go();
    }
    return candidates.length;
  }
}
