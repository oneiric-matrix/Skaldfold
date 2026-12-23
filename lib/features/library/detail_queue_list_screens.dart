import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' hide Column;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:skaldfold/core/archive/web_cover_helper.dart';
import 'package:skaldfold/core/auth/auth_service.dart';
import 'package:skaldfold/core/cloud/cloud_source.dart';
import 'package:skaldfold/core/cloud/google_drive_client.dart';
import 'package:skaldfold/core/cloud/web_comic_store_stub.dart'
    if (dart.library.js_interop) 'package:skaldfold/core/cloud/web_comic_store_web.dart'
    as web_store;
import 'package:skaldfold/core/state/library_providers.dart';
import 'package:skaldfold/core/theme/panel_pop_theme.dart';
import 'package:skaldfold/core/widgets/comic_card.dart';
import 'package:skaldfold/core/widgets/stitch_ui.dart';
import 'package:skaldfold/data/db/app_database.dart';
import 'package:skaldfold/features/library/home_screen.dart';

bool _isDownloadQueueRunning = false;
final List<Comic> _pendingDownloadQueue = [];

/// Downloads one or more Google Drive comics strictly sequentially (FIFO) into
/// the local offline cache, extracting first-page covers on Web so covers
/// reflect live across every screen immediately when each download completes.
Future<void> downloadComicsOffline(
  BuildContext context,
  WidgetRef ref,
  List<Comic> comics,
) async {
  if (comics.isEmpty) {
    return;
  }
  final db = ref.read(appDatabaseProvider);
  final existingCached = await db.select(db.cachedFiles).get();
  final cachedIds = existingCached.map((e) => e.comicId).toSet();
  final activeIds = ref.read(downloadingComicIdsProvider);
  final queuedIds = _pendingDownloadQueue.map((c) => c.id).toSet();

  final toAdd = comics
      .where(
        (c) =>
            !cachedIds.contains(c.id) &&
            !activeIds.contains(c.id) &&
            !queuedIds.contains(c.id),
      )
      .toList();

  if (toAdd.isEmpty) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Already downloaded or queued for download.'),
        ),
      );
    }
    return;
  }

  _pendingDownloadQueue.addAll(toAdd);
  ref.read(queuedDownloadIdsProvider.notifier).state =
      _pendingDownloadQueue.map((c) => c.id).toList();

  if (_isDownloadQueueRunning) {
    return;
  }
  _isDownloadQueueRunning = true;

  try {
    final sources = await db.select(db.comicSources).get();
    final sourceById = {for (final s in sources) s.id: s};

    while (_pendingDownloadQueue.isNotEmpty) {
      final comic = _pendingDownloadQueue.removeAt(0);
      ref.read(queuedDownloadIdsProvider.notifier).state =
          _pendingDownloadQueue.map((c) => c.id).toList();

      if (sourceById[comic.sourceId]?.kind != SourceKind.googleDrive) {
        continue;
      }

      ref.read(downloadingComicIdsProvider.notifier).update(
            (s) => {...s, comic.id},
          );
      ref.read(downloadProgressProvider.notifier).update(
            (m) => {...m, comic.id: null},
          );
      try {
        if (kIsWeb) {
          final uri = Uri.https(
            'www.googleapis.com',
            '/drive/v3/files/${comic.relativePathOrId}',
            {'alt': 'media', 'supportsAllDrives': 'true'},
          );
          final httpClient = http.Client();
          try {
            var token = await ref
                .read(authControllerProvider.notifier)
                .requireGoogleAccessToken();
            var request = http.Request('GET', uri)
              ..headers['Authorization'] = 'Bearer $token';
            var streamed = await httpClient.send(request);
            if (streamed.statusCode == 401) {
              await streamed.stream.drain<void>();
              await ref
                  .read(authControllerProvider.notifier)
                  .clearCachedGoogleAccessToken();
              try {
                token = await ref
                    .read(authControllerProvider.notifier)
                    .requireGoogleAccessToken(
                      forceRefresh: true,
                      interactive: true,
                    );
                request = http.Request('GET', uri)
                  ..headers['Authorization'] = 'Bearer $token';
                streamed = await httpClient.send(request);
              } on AuthException catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(e.message)),
                  );
                }
                _pendingDownloadQueue.clear();
                continue;
              }
            }
            if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
              await streamed.stream.drain<void>();
              continue;
            }
            final totalBytes = streamed.contentLength ?? 0;
            final builder = BytesBuilder(copy: false);
            var received = 0;
            var lastPercent = -1;
            await for (final chunk in streamed.stream) {
              builder.add(chunk);
              received += chunk.length;
              if (totalBytes > 0) {
                final fraction = (received / totalBytes).clamp(0.0, 1.0);
                final percent = (fraction * 100).floor();
                if (percent != lastPercent) {
                  lastPercent = percent;
                  ref.read(downloadProgressProvider.notifier).update(
                        (m) => {...m, comic.id: fraction},
                      );
                }
              }
            }
            final bytes = builder.takeBytes();
            await web_store.saveWebArchive(comic.id, bytes);
            await db.into(db.cachedFiles).insertOnConflictUpdate(
                  CachedFilesCompanion.insert(
                    comicId: Value(comic.id),
                    localPath: 'idb://comic_${comic.id}',
                    sizeBytes: bytes.length,
                    lastOpenedAt: Value(DateTime.now().toUtc()),
                  ),
                );
            // Only extract cover if missing, and avoid sending huge 60+ MB
            // archives wholesale into unrar.wasm (prevents iPad Safari OOM).
            final hasCover =
                comic.coverPath != null && comic.coverPath!.isNotEmpty;
            if (!hasCover) {
              try {
                final miniRar = tryTruncateRar4ToFirstImage(bytes);
                if (miniRar != null) {
                  await extractAndSaveWebCover(
                    db: db,
                    sourceId: comic.sourceId,
                    comicId: comic.id,
                    relativePathOrId: comic.relativePathOrId,
                    fallbackTitle: comic.title,
                    bytes: miniRar,
                    existingAuthor: comic.author,
                    existingSeries: comic.series,
                    existingIssueNumber: comic.issueNumber,
                    isPartialRange: true,
                  );
                } else if (bytes.length <= 60 * 1024 * 1024) {
                  await extractAndSaveWebCover(
                    db: db,
                    sourceId: comic.sourceId,
                    comicId: comic.id,
                    relativePathOrId: comic.relativePathOrId,
                    fallbackTitle: comic.title,
                    bytes: bytes,
                    existingAuthor: comic.author,
                    existingSeries: comic.series,
                    existingIssueNumber: comic.issueNumber,
                  );
                }
              } on Object {
                // Keep cached archive even if cover extraction fails.
              }
            }
          } finally {
            httpClient.close();
          }
        } else {
          final docs = await getApplicationDocumentsDirectory();
          final cacheManager = LruCacheManager(
            database: db,
            cacheDirectory: Directory(p.join(docs.path, 'cache')),
          );
          final client = GoogleDriveFolderClient(
            accessTokenProvider: () => ref
                .read(authControllerProvider.notifier)
                .requireGoogleAccessToken(),
            onUnauthorized: () => ref
                .read(authControllerProvider.notifier)
                .clearCachedGoogleAccessToken(),
          );
          final ext = p.extension(comic.title).isNotEmpty
              ? p.extension(comic.title)
              : '.cbr';
          await cacheManager.fetchOrGetCached(
            comicId: comic.id,
            remoteFileId: comic.relativePathOrId,
            fileExtension: ext,
            client: client,
          );
        }
      } on Object {
        // Continue draining remaining queued downloads.
      } finally {
        ref.read(downloadingComicIdsProvider.notifier).update(
              (s) => {...s}..remove(comic.id),
            );
        ref.read(downloadProgressProvider.notifier).update(
              (m) => {...m}..remove(comic.id),
            );
      }
    }
  } finally {
    _isDownloadQueueRunning = false;
    ref.read(queuedDownloadIdsProvider.notifier).state = const [];
  }
}

class ComicDetailScreen extends ConsumerWidget {
  const ComicDetailScreen({super.key, required this.comicId});

  final String comicId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = int.tryParse(comicId);
    final comics = ref.watch(comicsStreamProvider).valueOrNull ?? const <Comic>[];
    final comic = comics.where((c) => c.id == id).firstOrNull;
    final cachedIds =
        ref.watch(cachedComicIdsProvider).valueOrNull ?? const <int>{};
    final isOnline = ref.watch(isOnlineProvider);
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7);

    if (comic == null) {
      return Scaffold(
        appBar: AppBar(leading: const StitchBackButton()),
        body: const Center(child: Text('Comic not found.')),
      );
    }
    if (!isOnline && !cachedIds.contains(comic.id)) {
      return Scaffold(
        appBar: AppBar(leading: const StitchBackButton()),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'This comic is not downloaded for offline viewing.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    final pct = (comicProgress(comic) * 100).round();

    return Scaffold(
      appBar: AppBar(
        leading: const StitchBackButton(),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: StitchBadgePill(label: '$pct% READ', highlighted: true),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          SizedBox(
            height: 300,
            child: Center(
              child: SizedBox(
                width: 210,
                child: ComicCard(
                  title: '',
                  progress: comicProgress(comic),
                  isMissing: comic.isMissing,
                  coverWidget: buildCoverWidget(comic),
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            comic.title.toUpperCase(),
            textAlign: TextAlign.center,
            style: PanelPopTheme.display(32),
          ),
          const SizedBox(height: 4),
          Text(
            comic.author ?? 'Unknown author',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            '${comic.pageCount} pages · Page ${comic.currentPage + 1} of ${comic.pageCount}',
            textAlign: TextAlign.center,
            style: PanelPopTheme.mono(12, color: muted),
          ),
          const SizedBox(height: 24),
          StitchPrimaryButton(
            icon: Icons.menu_book,
            label: comic.currentPage > 0 ? 'Continue Reading' : 'Start Reading',
            onPressed: comic.isMissing
                ? null
                : () => context.push('/reader/${comic.id}'),
          ),
          const SizedBox(height: 12),
          Consumer(
            builder: (context, ref, _) {
              final cachedIds =
                  ref.watch(cachedComicIdsProvider).valueOrNull ?? const <int>{};
              final downloadingIds = ref.watch(downloadingComicIdsProvider);
              final isCached = cachedIds.contains(comic.id);
              final isDownloading = downloadingIds.contains(comic.id);
              return StitchOutlinedButton(
                icon: isCached
                    ? Icons.download_done
                    : (isDownloading ? Icons.downloading : Icons.download),
                label: isCached
                    ? 'Downloaded for Offline'
                    : (isDownloading
                        ? 'Downloading...'
                        : 'Download for Offline'),
                onPressed: comic.isMissing || isCached || isDownloading
                    ? null
                    : () => downloadComicsOffline(context, ref, [comic]),
              );
            },
          ),
          const SizedBox(height: 12),
          StitchOutlinedButton(
            icon: Icons.playlist_add,
            label: 'Add to Reading List',
            onPressed: comic.isMissing
                ? null
                : () async {
                    final lists =
                        ref.read(readingListsStreamProvider).valueOrNull ??
                            const <ReadingList>[];
                    if (lists.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Create a reading list on Home first.'),
                        ),
                      );
                      return;
                    }
                    await ref
                        .read(libraryActionsProvider)
                        .addComicToReadingList(
                          listId: lists.first.id,
                          comicId: comic.id,
                        );
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Added to "${lists.first.name}"')),
                      );
                    }
                  },
          ),
          const SizedBox(height: 12),
          StitchOutlinedButton(
            icon: Icons.queue_play_next,
            label: 'Add to Current Queue',
            onPressed: comic.isMissing
                ? null
                : () async {
                    await ref
                        .read(libraryActionsProvider)
                        .addToCurrentQueue(comic.id);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'Added "${comic.title}" to queue — downloading in background...',
                          ),
                        ),
                      );
                      final cachedIds =
                          ref.read(cachedComicIdsProvider).valueOrNull ??
                              const <int>{};
                      if (!cachedIds.contains(comic.id)) {
                        downloadComicsOffline(context, ref, [comic]);
                      }
                    }
                  },
          ),
        ],
      ),
    );
  }
}

class CurrentQueueScreen extends ConsumerWidget {
  const CurrentQueueScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final allQueue =
        ref.watch(currentQueueStreamProvider).valueOrNull ?? const <Comic>[];
    final cachedIds =
        ref.watch(cachedComicIdsProvider).valueOrNull ?? const <int>{};
    final isOnline = ref.watch(isOnlineProvider);
    final queue = isOnline
        ? allQueue
        : allQueue.where((c) => cachedIds.contains(c.id)).toList();
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7);

    return Scaffold(
      appBar: AppBar(
        leading: const StitchBackButton(),
        centerTitle: true,
        title: Text('CURRENT QUEUE', style: PanelPopTheme.display(26)),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: StitchBadgePill(
              label: '${queue.length}',
              highlighted: true,
            ),
          ),
        ],
      ),
      body: queue.isEmpty
          ? const Center(
              child: Text('No issues queued yet — long-press any comic to queue it up.'),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        StitchPrimaryButton(
                          icon: Icons.play_arrow,
                          label: 'Continue Reading',
                          onPressed: () =>
                              context.push('/reader/${queue.first.id}'),
                        ),
                        const SizedBox(height: 10),
                        StitchOutlinedButton(
                          icon: Icons.download,
                          label: 'Download All',
                          onPressed: () =>
                              downloadComicsOffline(context, ref, queue),
                        ),
                        const SizedBox(height: 10),
                        StitchOutlinedButton(
                          icon: Icons.playlist_add,
                          label: 'Convert to Reading List',
                          onPressed: () async {
                            final listId = await ref
                                .read(libraryActionsProvider)
                                .convertQueueToReadingList('Queue List');
                            if (context.mounted) {
                              context.push('/list/$listId');
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                const Text(
                  'Up Next (hold & drag to reorder)',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                ReorderableListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  itemCount: queue.length,
                  onReorder: (oldIndex, newIndex) {
                    ref
                        .read(libraryActionsProvider)
                        .reorderCurrentQueue(oldIndex, newIndex);
                  },
                  itemBuilder: (context, index) {
                    final comic = queue[index];
                    return ReorderableDelayedDragStartListener(
                      key: ValueKey('queue_item_${comic.id}'),
                      index: index,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Card(
                          child: ListTile(
                            contentPadding: const EdgeInsets.all(12),
                            leading: SizedBox(
                              width: 48,
                              child: ComicCard(
                                title: '',
                                coverWidget: buildCoverWidget(comic),
                              ),
                            ),
                            title: Text(
                              comic.title,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${comic.author ?? 'Unknown'} · ${comic.pageCount} pages',
                                  style: PanelPopTheme.mono(11, color: muted),
                                ),
                                const SizedBox(height: 6),
                                LinearProgressIndicator(
                                  value: comicProgress(comic),
                                  backgroundColor: Colors.black38,
                                  valueColor:
                                      const AlwaysStoppedAnimation<Color>(
                                    PanelPopTheme.tangerinePop,
                                  ),
                                ),
                              ],
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Remove from queue',
                                  icon: const Icon(Icons.delete_outline),
                                  onPressed: () {
                                    ref
                                        .read(libraryActionsProvider)
                                        .removeFromCurrentQueue(comic.id);
                                  },
                                ),
                                const Icon(Icons.drag_handle),
                              ],
                            ),
                            enabled: !comic.isMissing,
                            onTap: comic.isMissing
                                ? null
                                : () => context.push('/comic/${comic.id}'),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
    );
  }
}

final readingListItemsProvider =
    StreamProvider.family<List<Comic>, int>((ref, listId) {
  final db = ref.watch(appDatabaseProvider);
  final query = db.select(db.readingListItems).join([
    innerJoin(db.comics, db.comics.id.equalsExp(db.readingListItems.comicId)),
  ])
    ..where(db.readingListItems.listId.equals(listId))
    ..orderBy([OrderingTerm.asc(db.readingListItems.position)]);
  return query
      .watch()
      .map((rows) => rows.map((row) => row.readTable(db.comics)).toList());
});

class ReadingListScreen extends ConsumerWidget {
  const ReadingListScreen({super.key, required this.listId});

  final String listId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final numericId = int.tryParse(listId);
    final allItems = numericId == null
        ? const <Comic>[]
        : (ref.watch(readingListItemsProvider(numericId)).valueOrNull ??
            const <Comic>[]);
    final cachedIds =
        ref.watch(cachedComicIdsProvider).valueOrNull ?? const <int>{};
    final isOnline = ref.watch(isOnlineProvider);
    final items = isOnline
        ? allItems
        : allItems.where((c) => cachedIds.contains(c.id)).toList();
    final lists =
        ref.watch(readingListsStreamProvider).valueOrNull ?? const <ReadingList>[];
    final listName =
        lists.where((l) => l.id == numericId).firstOrNull?.name ?? 'READING LIST';
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7);

    return Scaffold(
      appBar: AppBar(
        leading: const StitchBackButton(),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: StitchBadgePill(label: '${items.length} ISSUES'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(listName.toUpperCase(), style: PanelPopTheme.display(32)),
          const SizedBox(height: 6),
          Text(
            'Starting this list opens the ongoing comic in the Reader and replaces your current queue.',
            style: TextStyle(fontSize: 13, color: muted),
          ),
          const SizedBox(height: 18),
          if (items.isNotEmpty) ...[
            StitchPrimaryButton(
              icon: Icons.play_circle_outline,
              label: 'Start Reading List',
              onPressed: numericId == null
                  ? null
                  : () async {
                      await ref
                          .read(libraryActionsProvider)
                          .setQueueFromReadingList(numericId);
                      if (context.mounted) {
                        context.push('/reader/${items.first.id}');
                      }
                    },
            ),
            const SizedBox(height: 10),
            StitchOutlinedButton(
              icon: Icons.download,
              label: 'Download All',
              onPressed: () => downloadComicsOffline(context, ref, items),
            ),
            const SizedBox(height: 10),
            StitchOutlinedButton(
              icon: Icons.queue_play_next,
              label: 'Make Current Queue',
              onPressed: numericId == null
                  ? null
                  : () async {
                      await ref
                          .read(libraryActionsProvider)
                          .setQueueFromReadingList(numericId);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Replaced Current Queue.'),
                          ),
                        );
                      }
                    },
            ),
            const SizedBox(height: 22),
            const Text(
              'Comics in List',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            for (final comic in items) ...[
              Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.all(12),
                  leading: SizedBox(
                    width: 48,
                    child: ComicCard(
                      title: '',
                      coverWidget: buildCoverWidget(comic),
                    ),
                  ),
                  title: Text(
                    comic.title,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    '${comic.author ?? 'Unknown'} · ${comic.pageCount} pages',
                    style: PanelPopTheme.mono(11, color: muted),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  enabled: !comic.isMissing,
                  onTap: comic.isMissing
                      ? null
                      : () => context.push('/comic/${comic.id}'),
                ),
              ),
              const SizedBox(height: 10),
            ],
          ] else
            const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('No comics in this reading list yet.'),
              ),
            ),
        ],
      ),
    );
  }
}
