import 'package:drift/drift.dart';

part 'app_database.g.dart';

/// Source type for a comic folder.
enum SourceKind {
  local,
  googleDrive,
  iCloud,
}

/// Reading direction override.
enum ReadingDirection {
  ltr,
  rtl,
}

/// Linked folder sources (local, Google Drive, iCloud).
class ComicSources extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  TextColumn get kind => textEnum<SourceKind>()();
  TextColumn get uriOrId => text().unique()();
  DateTimeColumn get addedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get lastScannedAt => dateTime().nullable()();
}

/// Indexed comics with stable identity `(sourceId, relativePathOrId)`.
class Comics extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get sourceId => integer().references(ComicSources, #id)();
  TextColumn get relativePathOrId => text()();
  TextColumn get title => text()();
  TextColumn get author => text().nullable()();
  TextColumn get series => text().nullable()();
  TextColumn get issueNumber => text().nullable()();
  IntColumn get pageCount => integer().withDefault(const Constant(0))();
  TextColumn get coverPath => text().nullable()();
  BoolColumn get isMissing => boolean().withDefault(const Constant(false))();
  BoolColumn get scanCompleted => boolean().withDefault(const Constant(false))();
  IntColumn get currentPage => integer().withDefault(const Constant(0))();
  BoolColumn get isCompleted => boolean().withDefault(const Constant(false))();
  TextColumn get readingDirection => textEnum<ReadingDirection>().nullable()();
  DateTimeColumn get lastReadAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  List<Set<Column>> get uniqueKeys => [
        {sourceId, relativePathOrId},
      ];
}

/// User-created reading lists.
class ReadingLists extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}

/// Ordered items within a reading list.
class ReadingListItems extends Table {
  IntColumn get listId => integer().references(ReadingLists, #id)();
  IntColumn get comicId => integer().references(Comics, #id)();
  IntColumn get position => integer()();
  DateTimeColumn get addedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {listId, comicId};
}

/// Ordered items in the active reading queue.
class CurrentQueue extends Table {
  IntColumn get comicId => integer().references(Comics, #id)();
  IntColumn get position => integer()();
  DateTimeColumn get addedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {comicId};
}

/// Key-value app settings (theme, cache limit, active queue list id, etc.).
class AppSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {key};
}

/// Tracks downloaded cloud comics in the app's data folder for LRU eviction.
class CachedFiles extends Table {
  IntColumn get comicId => integer().references(Comics, #id)();
  TextColumn get localPath => text()();
  IntColumn get sizeBytes => integer()();
  DateTimeColumn get lastOpenedAt =>
      dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {comicId};
}

/// Default LRU cache limit: 2 GB.
const int kDefaultLruCacheLimitBytes = 2 * 1024 * 1024 * 1024;

@DriftDatabase(
  tables: [
    ComicSources,
    Comics,
    ReadingLists,
    ReadingListItems,
    CurrentQueue,
    AppSettings,
    CachedFiles,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (Migrator m) async {
          await m.createAll();
        },
        onUpgrade: (Migrator m, int from, int to) async {
          if (from < 2) {
            await m.addColumn(comics, comics.scanCompleted);
            // Treat existing comics that already have a cover as scanned so
            // they aren't unnecessarily re-scanned after upgrade.
            await customStatement(
              "UPDATE comics SET scan_completed = 1 WHERE cover_path IS NOT NULL AND cover_path != ''",
            );
          }
        },
      );

  /// Marks [comicId] as having completed metadata and cover scanning.
  Future<void> markComicScanCompleted(int comicId, {DateTime? now}) async {
    final timestamp = now ?? DateTime.now().toUtc();
    await (update(comics)..where((t) => t.id.equals(comicId))).write(
      ComicsCompanion(
        scanCompleted: const Value(true),
        updatedAt: Value(timestamp),
      ),
    );
  }

  /// Inserts a newly discovered comic or updates an existing one matched by
  /// `(sourceId, relativePathOrId)`. Restores `isMissing` to `false` if found
  /// again after a previous rescan.
  Future<int> upsertComicFromScan({
    required int sourceId,
    required String relativePathOrId,
    required String title,
    String? author,
    String? series,
    String? issueNumber,
    int pageCount = 0,
    String? coverPath,
    bool? scanCompleted,
    DateTime? now,
  }) async {
    final timestamp = now ?? DateTime.now().toUtc();
    final existing = await (select(comics)
          ..where(
            (t) =>
                t.sourceId.equals(sourceId) &
                t.relativePathOrId.equals(relativePathOrId),
          ))
        .getSingleOrNull();

    if (existing == null) {
      return into(comics).insert(
        ComicsCompanion.insert(
          sourceId: sourceId,
          relativePathOrId: relativePathOrId,
          title: title,
          author: Value(author),
          series: Value(series),
          issueNumber: Value(issueNumber),
          pageCount: Value(pageCount),
          coverPath: Value(coverPath),
          isMissing: const Value(false),
          scanCompleted: Value(scanCompleted ?? false),
          createdAt: Value(timestamp),
          updatedAt: Value(timestamp),
        ),
      );
    }

    await (update(comics)..where((t) => t.id.equals(existing.id))).write(
      ComicsCompanion(
        title: Value(title),
        author: Value(author ?? existing.author),
        series: Value(series ?? existing.series),
        issueNumber: Value(issueNumber ?? existing.issueNumber),
        pageCount: Value(pageCount > 0 ? pageCount : existing.pageCount),
        coverPath: Value(coverPath ?? existing.coverPath),
        isMissing: const Value(false),
        scanCompleted: scanCompleted != null
            ? Value(scanCompleted)
            : const Value.absent(),
        updatedAt: Value(timestamp),
      ),
    );
    return existing.id;
  }

  /// Marks any comic belonging to [sourceId] whose `relativePathOrId` is not
  /// in [seenKeys] as missing without deleting it or its progress/list links.
  Future<int> markMissingComicsForSource({
    required int sourceId,
    required Set<String> seenKeys,
    DateTime? now,
  }) async {
    final timestamp = now ?? DateTime.now().toUtc();
    final sourceComics = await (select(comics)
          ..where((t) => t.sourceId.equals(sourceId)))
        .get();
    final cachedRows = await select(cachedFiles).get();
    final cachedIds = cachedRows.map((r) => r.comicId).toSet();

    var markedCount = 0;
    for (final comic in sourceComics) {
      final isSeen = seenKeys.contains(comic.relativePathOrId);
      final isCached = cachedIds.contains(comic.id);
      if (!isSeen && !isCached && !comic.isMissing) {
        await (update(comics)..where((t) => t.id.equals(comic.id))).write(
          ComicsCompanion(
            isMissing: const Value(true),
            updatedAt: Value(timestamp),
          ),
        );
        markedCount++;
      } else if (!isSeen && isCached && comic.isMissing) {
        await (update(comics)..where((t) => t.id.equals(comic.id))).write(
          ComicsCompanion(
            isMissing: const Value(false),
            updatedAt: Value(timestamp),
          ),
        );
      }
    }
    return markedCount;
  }

  /// Updates reading progress for [comicId] and marks it completed when
  /// [currentPage] reaches the final page (`pageCount - 1`).
  Future<void> updateReadingProgress({
    required int comicId,
    required int currentPage,
    required int pageCount,
    DateTime? now,
  }) async {
    final timestamp = now ?? DateTime.now().toUtc();
    final safePage = currentPage < 0 ? 0 : currentPage;
    final completed = pageCount > 0 && safePage >= pageCount - 1;
    await (update(comics)..where((t) => t.id.equals(comicId))).write(
      ComicsCompanion(
        currentPage: Value(safePage),
        pageCount: Value(pageCount),
        isCompleted: Value(completed),
        lastReadAt: Value(timestamp),
        updatedAt: Value(timestamp),
      ),
    );
  }

  /// Returns cached files ordered oldest-first that should be evicted so total
  /// cache usage fits within [limitBytes].
  Future<List<CachedFile>> selectLruEvictionCandidates({
    int limitBytes = kDefaultLruCacheLimitBytes,
  }) async {
    final files = await (select(cachedFiles)
          ..orderBy([(t) => OrderingTerm.asc(t.lastOpenedAt)]))
        .get();

    var totalBytes = files.fold<int>(0, (sum, f) => sum + f.sizeBytes);
    if (totalBytes <= limitBytes) {
      return const [];
    }

    final toEvict = <CachedFile>[];
    for (final file in files) {
      if (totalBytes <= limitBytes) {
        break;
      }
      toEvict.add(file);
      totalBytes -= file.sizeBytes;
    }
    return toEvict;
  }
}
