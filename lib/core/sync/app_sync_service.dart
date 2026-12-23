import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skaldfold/core/auth/auth_service.dart';
import 'package:skaldfold/core/cloud/google_drive_client.dart';
import 'package:skaldfold/core/state/library_providers.dart';
import 'package:skaldfold/core/sync/sync_engine.dart';
import 'package:skaldfold/core/widgets/connectivity_stub.dart'
    if (dart.library.js_interop) 'package:skaldfold/core/widgets/connectivity_web.dart'
    as conn;
import 'package:skaldfold/data/db/app_database.dart';

const String _kDeviceIdKey = 'skaldfold_sync_device_id';

/// Whether a Google Drive `appDataFolder` sync is currently running.
final isSyncingProvider = StateProvider<bool>((ref) => false);

/// Timestamp of the last completed cross-device sync in this session.
final lastSyncedAtProvider = StateProvider<DateTime?>((ref) => null);

Future<String> _getOrCreateDeviceId() async {
  final prefs = await SharedPreferences.getInstance();
  final existing = prefs.getString(_kDeviceIdKey);
  if (existing != null && existing.isNotEmpty) {
    return existing;
  }
  final generated =
      '${kIsWeb ? 'web' : 'app'}_${DateTime.now().toUtc().microsecondsSinceEpoch}';
  await prefs.setString(_kDeviceIdKey, generated);
  return generated;
}

/// Builds a portable [SyncSnapshot] from [db] keyed by each comic's stable
/// `relativePathOrId` (Google Drive file ID on cloud sources).
Future<SyncSnapshot> buildLocalSyncSnapshot(
  AppDatabase db, {
  required String deviceId,
}) async {
  final comics = await db.select(db.comics).get();
  final keyById = <int, String>{};
  final records = <String, SyncComicRecord>{};
  for (final comic in comics) {
    final key = comic.relativePathOrId;
    keyById[comic.id] = key;
    records[key] = SyncComicRecord(
      key: key,
      currentPage: comic.currentPage,
      isCompleted: comic.isCompleted,
      updatedAtUtc: comic.updatedAt.toUtc(),
      readingDirection: comic.readingDirection?.name,
    );
  }

  final lists = await db.select(db.readingLists).get();
  final listItems = await (db.select(db.readingListItems)
        ..orderBy([(t) => OrderingTerm.asc(t.position)]))
      .get();
  final itemsByListId = <int, List<String>>{};
  for (final item in listItems) {
    final key = keyById[item.comicId];
    if (key != null) {
      itemsByListId.putIfAbsent(item.listId, () => <String>[]).add(key);
    }
  }
  final readingLists = <String, List<String>>{
    for (final list in lists) list.name: itemsByListId[list.id] ?? <String>[],
  };

  return SyncSnapshot(
    deviceId: deviceId,
    records: records,
    readingLists: readingLists,
  );
}

/// Applies a merged [SyncSnapshot] back into [db] using Last-Write-Wins for
/// reading progress and additive union for reading lists.
Future<int> applyMergedSyncSnapshot(
  AppDatabase db,
  SyncSnapshot merged,
) async {
  var updatedCount = 0;
  final comics = await db.select(db.comics).get();
  final comicByKey = <String, Comic>{
    for (final comic in comics) comic.relativePathOrId: comic,
  };

  for (final entry in merged.records.entries) {
    final local = comicByKey[entry.key];
    if (local == null) {
      continue;
    }
    final remote = entry.value;
    if (remote.updatedAtUtc.isAfter(local.updatedAt.toUtc())) {
      ReadingDirection? direction;
      if (remote.readingDirection != null) {
        for (final value in ReadingDirection.values) {
          if (value.name == remote.readingDirection) {
            direction = value;
            break;
          }
        }
      }
      await (db.update(db.comics)..where((t) => t.id.equals(local.id))).write(
        ComicsCompanion(
          currentPage: Value(remote.currentPage),
          isCompleted: Value(remote.isCompleted),
          readingDirection: Value(direction ?? local.readingDirection),
          updatedAt: Value(remote.updatedAtUtc),
        ),
      );
      updatedCount++;
    }
  }

  if (merged.readingLists.isNotEmpty) {
    final existingLists = await db.select(db.readingLists).get();
    final listIdByName = <String, int>{
      for (final list in existingLists) list.name: list.id,
    };
    final existingItems = await db.select(db.readingListItems).get();
    final existingPairs = <String>{
      for (final item in existingItems) '${item.listId}:${item.comicId}',
    };
    final maxPosByList = <int, int>{};
    for (final item in existingItems) {
      final current = maxPosByList[item.listId] ?? -1;
      if (item.position > current) {
        maxPosByList[item.listId] = item.position;
      }
    }

    for (final entry in merged.readingLists.entries) {
      var listId = listIdByName[entry.key];
      if (listId == null) {
        listId = await db.into(db.readingLists).insert(
              ReadingListsCompanion.insert(name: entry.key),
            );
        listIdByName[entry.key] = listId;
      }
      for (final key in entry.value) {
        final comic = comicByKey[key];
        if (comic == null) {
          continue;
        }
        final pairKey = '$listId:${comic.id}';
        if (existingPairs.add(pairKey)) {
          final nextPos = (maxPosByList[listId] ?? -1) + 1;
          maxPosByList[listId] = nextPos;
          await db.into(db.readingListItems).insert(
                ReadingListItemsCompanion.insert(
                  listId: listId,
                  comicId: comic.id,
                  position: nextPos,
                ),
              );
          updatedCount++;
        }
      }
    }
  }

  return updatedCount;
}

/// Syncs reading progress and reading lists with Google Drive `appDataFolder`
/// (`skaldfold-sync.json`). Returns the number of local updates applied, or
/// throws on manual sync failure.
Future<int> syncWithGoogleDriveAppData(
  WidgetRef ref, {
  bool silent = false,
}) async {
  if (!conn.isBrowserOnline()) {
    if (!silent) {
      throw const AuthException('No internet connection — cannot sync right now.');
    }
    return 0;
  }
  final session = ref.read(authControllerProvider);
  if (session?.isGoogleLinked != true) {
    if (!silent) {
      throw const AuthException('Link your Google account to enable sync.');
    }
    return 0;
  }
  if (silent && kIsWeb && !session!.hasValidCachedGoogleToken) {
    return 0;
  }
  if (ref.read(isSyncingProvider)) {
    return 0;
  }

  ref.read(isSyncingProvider.notifier).state = true;
  try {
    final db = ref.read(appDatabaseProvider);
    final deviceId = await _getOrCreateDeviceId();
    final local = await buildLocalSyncSnapshot(db, deviceId: deviceId);
    final transport = GoogleDriveAppDataSyncTransport(
      accessTokenProvider: () => ref
          .read(authControllerProvider.notifier)
          .requireGoogleAccessToken(interactive: !silent),
      onUnauthorized: () => ref
          .read(authControllerProvider.notifier)
          .clearCachedGoogleAccessToken(),
    );
    final coordinator = SyncCoordinator(driveAppDataTransport: transport);
    final merged = await coordinator.syncNow(local);
    final updated = await applyMergedSyncSnapshot(db, merged);
    ref.read(lastSyncedAtProvider.notifier).state = DateTime.now().toUtc();
    return updated;
  } on Object {
    if (!silent) {
      rethrow;
    }
    return 0;
  } finally {
    ref.read(isSyncingProvider.notifier).state = false;
  }
}
