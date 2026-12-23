import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skaldfold/core/cloud/cloud_source.dart';
import 'package:skaldfold/core/metadata/cover_ocr.dart';
import 'package:skaldfold/core/metadata/metadata_lookup.dart';
import 'package:skaldfold/core/scanner/folder_scanner.dart';
import 'package:skaldfold/core/state/db_connection_native.dart'
    if (dart.library.js_interop) 'package:skaldfold/core/state/db_connection_web.dart'
    as db_conn;
import 'package:skaldfold/core/widgets/connectivity_stub.dart'
    if (dart.library.js_interop) 'package:skaldfold/core/widgets/connectivity_web.dart'
    as conn;
import 'package:skaldfold/data/db/app_database.dart';

/// Opens the persistent database for the active platform (native SQLite or Web IndexedDB).
AppDatabase openDefaultAppDatabase() => db_conn.openDefaultAppDatabase();

/// Provides the active [AppDatabase] (override with an in-memory instance in tests).
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = openDefaultAppDatabase();
  ref.onDispose(db.close);
  return db;
});

/// Reactive stream of all linked comic folder sources.
final comicSourcesStreamProvider = StreamProvider<List<ComicSource>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.comicSources)
        ..orderBy([(t) => OrderingTerm.asc(t.name)]))
      .watch();
});

/// Reactive stream of all indexed comics.
final comicsStreamProvider = StreamProvider<List<Comic>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.comics)..orderBy([(t) => OrderingTerm.asc(t.title)]))
      .watch();
});

/// Reactive stream of all user-created reading lists.
final readingListsStreamProvider = StreamProvider<List<ReadingList>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.readingLists)
        ..orderBy([(t) => OrderingTerm.asc(t.name)]))
      .watch();
});

/// Reactive stream of comics currently in the active queue, ordered by position.
final currentQueueStreamProvider = StreamProvider<List<Comic>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final query = db.select(db.currentQueue).join([
    innerJoin(db.comics, db.comics.id.equalsExp(db.currentQueue.comicId)),
  ])
    ..orderBy([OrderingTerm.asc(db.currentQueue.position)]);
  return query.watch().map(
        (rows) => rows.map((row) => row.readTable(db.comics)).toList(),
      );
});

/// Domain actions mutating the local Drift database and scanning sources.
class LibraryActions {
  const LibraryActions(this.db);

  final AppDatabase db;

  /// Appends [comicId] to the current reading queue if not already present.
  Future<void> addToCurrentQueue(int comicId) async {
    final existing = await (db.select(db.currentQueue)
          ..where((t) => t.comicId.equals(comicId)))
        .getSingleOrNull();
    if (existing != null) {
      return;
    }
    final all = await db.select(db.currentQueue).get();
    final nextPos = all.isEmpty
        ? 0
        : all.map((e) => e.position).reduce((a, b) => a > b ? a : b) + 1;
    await db.into(db.currentQueue).insert(
          CurrentQueueCompanion.insert(
            comicId: Value(comicId),
            position: nextPos,
          ),
        );
  }

  /// Removes [comicId] from the current reading queue and compacts positions.
  Future<void> removeFromCurrentQueue(int comicId) async {
    await db.transaction(() async {
      await (db.delete(db.currentQueue)
            ..where((t) => t.comicId.equals(comicId)))
          .go();
      final remaining = await (db.select(db.currentQueue)
            ..orderBy([(t) => OrderingTerm.asc(t.position)]))
          .get();
      for (var i = 0; i < remaining.length; i++) {
        await (db.update(db.currentQueue)
              ..where((t) => t.comicId.equals(remaining[i].comicId)))
            .write(CurrentQueueCompanion(position: Value(i)));
      }
    });
  }

  /// Reorders the current reading queue from [oldIndex] to [newIndex] and
  /// persists the new order to the local database.
  Future<void> reorderCurrentQueue(int oldIndex, int newIndex) async {
    await db.transaction(() async {
      final items = await (db.select(db.currentQueue)
            ..orderBy([(t) => OrderingTerm.asc(t.position)]))
          .get();
      if (oldIndex < 0 || oldIndex >= items.length) {
        return;
      }
      var targetIndex = newIndex;
      if (oldIndex < targetIndex) {
        targetIndex -= 1;
      }
      if (targetIndex < 0 || targetIndex >= items.length) {
        return;
      }
      final moved = items.removeAt(oldIndex);
      items.insert(targetIndex, moved);
      for (var i = 0; i < items.length; i++) {
        await (db.update(db.currentQueue)
              ..where((t) => t.comicId.equals(items[i].comicId)))
            .write(CurrentQueueCompanion(position: Value(i)));
      }
    });
  }

  /// Creates a new reading list and returns its generated ID.
  Future<int> createReadingList(String name) {
    final trimmed = name.trim();
    return db.into(db.readingLists).insert(
          ReadingListsCompanion.insert(name: trimmed.isEmpty ? 'Untitled List' : trimmed),
        );
  }

  /// Adds [comicId] to reading list [listId] if not already in that list.
  Future<void> addComicToReadingList({
    required int listId,
    required int comicId,
  }) async {
    final existing = await (db.select(db.readingListItems)
          ..where((t) => t.listId.equals(listId) & t.comicId.equals(comicId)))
        .getSingleOrNull();
    if (existing != null) {
      return;
    }
    final items = await (db.select(db.readingListItems)
          ..where((t) => t.listId.equals(listId)))
        .get();
    final nextPos = items.isEmpty
        ? 0
        : items.map((e) => e.position).reduce((a, b) => a > b ? a : b) + 1;
    await db.into(db.readingListItems).insert(
          ReadingListItemsCompanion.insert(
            listId: listId,
            comicId: comicId,
            position: nextPos,
          ),
        );
  }

  /// Creates a reading list named [name] populated with the current queue items.
  Future<int> convertQueueToReadingList(String name) async {
    final listId = await createReadingList(name);
    final queue = await (db.select(db.currentQueue)
          ..orderBy([(t) => OrderingTerm.asc(t.position)]))
        .get();
    for (var i = 0; i < queue.length; i++) {
      await db.into(db.readingListItems).insert(
            ReadingListItemsCompanion.insert(
              listId: listId,
              comicId: queue[i].comicId,
              position: i,
            ),
          );
    }
    return listId;
  }

  /// Replaces the current queue with the comics from reading list [listId].
  Future<void> setQueueFromReadingList(int listId) async {
    await db.transaction(() async {
      await db.delete(db.currentQueue).go();
      final items = await (db.select(db.readingListItems)
            ..where((t) => t.listId.equals(listId))
            ..orderBy([(t) => OrderingTerm.asc(t.position)]))
          .get();
      for (var i = 0; i < items.length; i++) {
        await db.into(db.currentQueue).insert(
              CurrentQueueCompanion.insert(
                comicId: Value(items[i].comicId),
                position: i,
              ),
            );
      }
    });
  }

  /// Deletes a linked folder source and its indexed comic entries.
  Future<void> removeSource(int sourceId) async {
    await db.transaction(() async {
      final sourceComics = await (db.select(db.comics)
            ..where((t) => t.sourceId.equals(sourceId)))
          .get();
      final comicIds = sourceComics.map((c) => c.id).toList();
      if (comicIds.isNotEmpty) {
        await (db.delete(db.currentQueue)
              ..where((t) => t.comicId.isIn(comicIds)))
            .go();
        await (db.delete(db.readingListItems)
              ..where((t) => t.comicId.isIn(comicIds)))
            .go();
        await (db.delete(db.cachedFiles)
              ..where((t) => t.comicId.isIn(comicIds)))
            .go();
        await (db.delete(db.comics)
              ..where((t) => t.sourceId.equals(sourceId)))
            .go();
      }
      await (db.delete(db.comicSources)
            ..where((t) => t.id.equals(sourceId)))
          .go();
    });
  }

  /// Rescans all registered local and Google Drive folder sources.
  /// Stops immediately with zero changes if [isOnline] returns `false`, and
  /// skips any comic matching [shouldSkipComic] (e.g. the comic currently open
  /// in the Reader).
  Future<ScanResult> rescanAllSources({
    Directory? coversDirectory,
    Directory? tempDirectory,
    CloudFolderClient? googleDriveClient,
    ScanProgressCallback? onProgress,
    void Function(int comicId, bool isScanning)? onScanningChanged,
    void Function(int comicId, String? stage)? onScanStageChanged,
    bool Function()? isOnline,
    bool Function(int comicId)? shouldSkipComic,
  }) async {
    final online = isOnline ?? conn.isBrowserOnline;
    if (!online()) {
      return const ScanResult(
        addedOrUpdatedCount: 0,
        markedMissingCount: 0,
      );
    }
    final scanner = FolderScanner(
      database: db,
      coversDirectory: coversDirectory,
      tempDirectory: tempDirectory,
      coverOcr: PlatformCoverTextRecognizer(),
      metadataLookup: OpenLibraryComicMetadataLookup(),
    );
    final sources = await db.select(db.comicSources).get();

    var added = 0;
    var missing = 0;
    final errors = <String>[];
    final driveEntryNames = <int, Map<String, String>>{};
    final driveSources = <ComicSource>[];

    // Phase 1: Reconcile ALL added folders and sub-folders first.
    for (final source in sources) {
      if (!online()) {
        return ScanResult(
          addedOrUpdatedCount: added,
          markedMissingCount: missing,
          errors: errors,
        );
      }
      if (source.kind == SourceKind.local) {
        final res = await scanner.scanLocalSource(
          source,
          onProgress: onProgress,
        );
        added += res.addedOrUpdatedCount;
        missing += res.markedMissingCount;
        errors.addAll(res.errors);
      } else if (source.kind == SourceKind.googleDrive) {
        if (googleDriveClient == null) {
          errors.add(
            '${source.name}: Link your Google account to scan Drive folders.',
          );
          continue;
        }
        final reconciled = await scanner.reconcileGoogleDriveSource(
          source,
          googleDriveClient,
          isOnline: online,
        );
        added += reconciled.addedCount;
        missing += reconciled.markedMissingCount;
        errors.addAll(reconciled.errors);
        driveEntryNames[source.id] = reconciled.entryNamesById;
        driveSources.add(source);
      }
    }

    // Phase 2: Sequentially scan metadata & cover for all pending Drive comics
    // whose scanCompleted flag is false.
    var scannedPending = 0;
    if (googleDriveClient != null && online()) {
      for (final source in driveSources) {
        if (!online()) {
          break;
        }
        final pendingRes = await scanner.scanPendingGoogleDriveComics(
          source,
          googleDriveClient,
          entryNamesById: driveEntryNames[source.id] ?? const {},
          onProgress: onProgress,
          onScanningChanged: onScanningChanged,
          onScanStageChanged: onScanStageChanged,
          isOnline: online,
          shouldSkipComic: shouldSkipComic,
        );
        scannedPending += pendingRes.scannedCount;
        errors.addAll(pendingRes.errors);
      }
    }

    return ScanResult(
      addedOrUpdatedCount: scannedPending >= added ? scannedPending : added,
      markedMissingCount: missing,
      errors: errors,
    );
  }

  /// Rescans all registered local folder sources and returns aggregate counts.
  Future<ScanResult> rescanAllLocalSources({Directory? coversDirectory}) async {
    final scanner = FolderScanner(
      database: db,
      coversDirectory: coversDirectory,
      coverOcr: PlatformCoverTextRecognizer(),
      metadataLookup: OpenLibraryComicMetadataLookup(),
    );
    final sources = await (db.select(db.comicSources)
          ..where((t) => t.kind.equalsValue(SourceKind.local)))
        .get();

    var added = 0;
    var missing = 0;
    final errors = <String>[];
    for (final source in sources) {
      final res = await scanner.scanLocalSource(source);
      added += res.addedOrUpdatedCount;
      missing += res.markedMissingCount;
      errors.addAll(res.errors);
    }
    return ScanResult(
      addedOrUpdatedCount: added,
      markedMissingCount: missing,
      errors: errors,
    );
  }
}

/// Reactive set of comic IDs that have a locally cached offline archive.
final cachedComicIdsProvider = StreamProvider<Set<int>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return db
      .select(db.cachedFiles)
      .watch()
      .map((rows) => rows.map((r) => r.comicId).toSet());
});

/// Reactive mapping of reading list ID -> set of comic IDs in that list.
final readingListComicIdsProvider = StreamProvider<Map<int, Set<int>>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return db.select(db.readingListItems).watch().map((rows) {
    final map = <int, Set<int>>{};
    for (final row in rows) {
      map.putIfAbsent(row.listId, () => <int>{}).add(row.comicId);
    }
    return map;
  });
});

/// Live online/offline state shared across every screen.
final isOnlineProvider = StateProvider<bool>((ref) => conn.isBrowserOnline());

/// Reactive set of comic IDs currently being downloaded for offline reading.
final downloadingComicIdsProvider = StateProvider<Set<int>>((ref) => const {});

/// Per-comic download progress (`0.0`–`1.0`, or `null` for indeterminate).
final downloadProgressProvider =
    StateProvider<Map<int, double?>>((ref) => const {});

/// Reactive list of comic IDs waiting their turn in the sequential download queue.
final queuedDownloadIdsProvider = StateProvider<List<int>>((ref) => const []);

/// Global scan status shown at the top right of the Home AppBar.
enum GlobalScanState { idle, scanning, complete }

final globalScanStateProvider =
    StateProvider<GlobalScanState>((ref) => GlobalScanState.idle);

/// Reactive set of comic IDs whose cover/metadata scan is currently in progress.
final scanningComicIdsProvider = StateProvider<Set<int>>((ref) => const {});

/// Live per-comic scan stage label (e.g. `'COVER'`, `'EXTRACT'`, `'META'`).
final scanStatusProvider =
    StateProvider<Map<int, String>>((ref) => const {});

/// ID of the comic currently open in the Reader, so background scans skip it.
final activeReaderComicIdProvider = StateProvider<int?>((ref) => null);

final libraryActionsProvider = Provider<LibraryActions>((ref) {
  return LibraryActions(ref.watch(appDatabaseProvider));
});
