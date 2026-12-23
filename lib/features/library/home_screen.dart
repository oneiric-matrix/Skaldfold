import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:skaldfold/core/auth/auth_service.dart';
import 'package:skaldfold/core/cloud/google_drive_client.dart';
import 'package:skaldfold/core/cloud/web_comic_store_stub.dart'
    if (dart.library.js_interop) 'package:skaldfold/core/cloud/web_comic_store_web.dart'
    as web_store;
import 'package:skaldfold/core/scanner/folder_scanner.dart';
import 'package:skaldfold/core/state/library_providers.dart';
import 'package:skaldfold/core/sync/app_sync_service.dart';
import 'package:skaldfold/core/theme/panel_pop_theme.dart';
import 'package:skaldfold/core/widgets/comic_card.dart';
import 'package:skaldfold/core/widgets/connectivity_stub.dart'
    if (dart.library.js_interop) 'package:skaldfold/core/widgets/connectivity_web.dart'
    as conn;
import 'package:skaldfold/core/widgets/skaldfold_logo.dart';
import 'package:skaldfold/core/widgets/stitch_ui.dart';
import 'package:skaldfold/data/db/app_database.dart';
import 'package:skaldfold/features/library/detail_queue_list_screens.dart';

/// Computes reading progress fraction (0.0–1.0) for a [Comic].
double comicProgress(Comic comic) {
  if (comic.pageCount <= 0) {
    return 0.0;
  }
  return (comic.currentPage / comic.pageCount).clamp(0.0, 1.0);
}

/// Builds a cover widget from a local cached thumbnail path (native) or
/// IndexedDB cover bytes (`idb://cover_<id>`, Web PWA).
Widget? buildCoverWidget(Comic comic) {
  final coverPath = comic.coverPath;
  if (coverPath == null || coverPath.isEmpty) {
    return null;
  }
  if (kIsWeb || coverPath.startsWith('idb://')) {
    return _WebCoverImage(comicId: comic.id);
  }
  final file = File(coverPath);
  if (!file.existsSync()) {
    return null;
  }
  return Image.file(
    file,
    fit: BoxFit.cover,
    cacheWidth: 360,
    gaplessPlayback: true,
  );
}

/// In-memory cache of IndexedDB cover `Future`s so rebuilding cards never
/// re-reads IndexedDB or flickers blank.
final Map<int, Future<Uint8List?>> _webCoverFutureCache = {};

/// Clears the cached cover `Future` for [comicId] so a newly extracted cover
/// is displayed on the next build.
void invalidateWebCoverCache(int comicId) {
  _webCoverFutureCache.remove(comicId);
}

class _WebCoverImage extends StatelessWidget {
  const _WebCoverImage({required this.comicId});

  final int comicId;

  @override
  Widget build(BuildContext context) {
    final future = _webCoverFutureCache.putIfAbsent(
      comicId,
      () => web_store.readWebArchive(-comicId),
    );
    return FutureBuilder<Uint8List?>(
      future: future,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null || bytes.isEmpty) {
          return const SizedBox.shrink();
        }
        return Image.memory(
          bytes,
          fit: BoxFit.cover,
          cacheWidth: 360,
          gaplessPlayback: true,
        );
      },
    );
  }
}

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key, this.onRescan});

  final VoidCallback? onRescan;

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  static bool _didAutoResumeThisSession = false;
  bool _rescanning = false;
  bool _isOnline = true;
  bool _queueSelectMode = false;
  final Set<int> _selectedIds = {};

  @override
  void initState() {
    super.initState();
    _isOnline = conn.isBrowserOnline();
    conn.subscribeBrowserConnectivity((online) {
      if (!mounted) {
        return;
      }
      final wasOnline = _isOnline;
      if (_isOnline != online) {
        setState(() => _isOnline = online);
      }
      if (!online) {
        // Stop any active scan immediately when going offline.
        if (_rescanning) {
          setState(() => _rescanning = false);
        }
        ref.read(scanningComicIdsProvider.notifier).state = const {};
        ref.read(scanStatusProvider.notifier).state = const {};
        ref.read(globalScanStateProvider.notifier).state = GlobalScanState.idle;
      } else if (!wasOnline && online && widget.onRescan == null && !_rescanning) {
        // Automatically resume scanning when connectivity returns, without
        // disturbing the comic currently open in the Reader.
        _autoResumeOnReconnect();
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeAutoResumeScan());
  }

  Future<void> _autoResumeOnReconnect() async {
    if (!mounted || !conn.isBrowserOnline() || _rescanning) {
      return;
    }
    final session = ref.read(authControllerProvider);
    if (session?.isGoogleLinked != true) {
      return;
    }
    // Never trigger an interactive Google OAuth popup automatically on Web
    // without a user gesture (causes reload/crash loops in iPadOS Safari).
    if (kIsWeb && !session!.hasValidCachedGoogleToken) {
      return;
    }
    final sources = await ref
        .read(appDatabaseProvider)
        .select(ref.read(appDatabaseProvider).comicSources)
        .get();
    if (sources.isEmpty || !mounted || !conn.isBrowserOnline() || _rescanning) {
      return;
    }
    await syncWithGoogleDriveAppData(ref, silent: true);
    if (!mounted || !conn.isBrowserOnline() || _rescanning) {
      return;
    }
    await _handleRescan(silent: true);
  }

  /// Automatically resumes scanning once per session on app reopen when online.
  /// If all added items already have `scanCompleted == true`, first compares
  /// the added comic count against the total comic count across all folders
  /// and sub-folders; only triggers a rescan when folders contain more comics.
  Future<void> _maybeAutoResumeScan() async {
    if (_didAutoResumeThisSession ||
        !mounted ||
        widget.onRescan != null ||
        _rescanning) {
      return;
    }
    _didAutoResumeThisSession = true;
    if (!conn.isBrowserOnline()) {
      return;
    }
    final session = ref.read(authControllerProvider);
    if (session?.isGoogleLinked != true) {
      return;
    }
    // Never trigger an interactive Google OAuth popup automatically on Web
    // without a user gesture (causes reload/crash loops in iPadOS Safari).
    if (kIsWeb && !session!.hasValidCachedGoogleToken) {
      return;
    }
    final db = ref.read(appDatabaseProvider);
    final sources = await db.select(db.comicSources).get();
    if (sources.isEmpty || !mounted || !conn.isBrowserOnline() || _rescanning) {
      return;
    }

    final comics = await db.select(db.comics).get();
    await syncWithGoogleDriveAppData(ref, silent: true);
    if (!mounted || !conn.isBrowserOnline() || _rescanning) {
      return;
    }
    final hasPending = comics.any((c) => !c.scanCompleted && !c.isMissing);
    if (hasPending) {
      await _handleRescan(silent: true);
      return;
    }

    // All added items are marked scanCompleted: only rescan if the linked
    // folders & sub-folders contain more comics than currently added.
    final driveSources =
        sources.where((s) => s.kind == SourceKind.googleDrive).toList();
    if (driveSources.isEmpty) {
      return;
    }
    final driveSourceIds = driveSources.map((s) => s.id).toSet();
    final addedDriveCount =
        comics.where((c) => driveSourceIds.contains(c.sourceId)).length;

    final driveClient = GoogleDriveFolderClient(
      accessTokenProvider: () => ref
          .read(authControllerProvider.notifier)
          .requireGoogleAccessToken(interactive: false),
      onUnauthorized: () => ref
          .read(authControllerProvider.notifier)
          .clearCachedGoogleAccessToken(),
    );
    final scanner = FolderScanner(database: db);
    var folderComicCount = 0;
    for (final source in driveSources) {
      if (!conn.isBrowserOnline() || !mounted) {
        return;
      }
      folderComicCount += await scanner.countGoogleDriveComics(
        source,
        driveClient,
        isOnline: conn.isBrowserOnline,
      );
    }

    if (folderComicCount > addedDriveCount &&
        mounted &&
        conn.isBrowserOnline() &&
        !_rescanning) {
      await _handleRescan(silent: true);
    }
  }

  void _toggleSelected(int comicId) {
    setState(() {
      if (!_selectedIds.add(comicId)) {
        _selectedIds.remove(comicId);
      }
    });
  }

  Future<void> _addSelectedToQueue() async {
    final ids = _selectedIds.toList();
    if (ids.isEmpty) {
      return;
    }
    final actions = ref.read(libraryActionsProvider);
    for (final id in ids) {
      await actions.addToCurrentQueue(id);
    }
    if (mounted) {
      final allComics =
          ref.read(comicsStreamProvider).valueOrNull ?? const <Comic>[];
      final selectedComics =
          allComics.where((c) => ids.contains(c.id)).toList();
      setState(() => _selectedIds.clear());
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Added ${ids.length} comic(s) to queue — downloading...',
          ),
        ),
      );
      if (selectedComics.isNotEmpty) {
        downloadComicsOffline(context, ref, selectedComics);
      }
    }
  }

  Future<void> _showAddSelectedToListDialog() async {
    final ids = _selectedIds.toList();
    if (ids.isEmpty) {
      return;
    }
    final lists = ref.read(readingListsStreamProvider).valueOrNull ?? const [];
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Add ${ids.length} to Reading List'),
        content: lists.isEmpty
            ? const Text('No reading lists yet. Create a new one below.')
            : SizedBox(
                width: 300,
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final list in lists)
                      ListTile(
                        title: Text(list.name),
                        onTap: () async {
                          final actions = ref.read(libraryActionsProvider);
                          for (final id in ids) {
                            await actions.addComicToReadingList(
                              listId: list.id,
                              comicId: id,
                            );
                          }
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext);
                          }
                          if (mounted) {
                            setState(() => _selectedIds.clear());
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Added ${ids.length} comic(s) to "${list.name}".',
                                ),
                              ),
                            );
                          }
                        },
                      ),
                  ],
                ),
              ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.pop(dialogContext);
              final name = await showDialog<String>(
                context: context,
                builder: (_) => const _NameInputDialog(
                  title: 'New Reading List',
                  label: 'List name',
                  actionLabel: 'Create',
                ),
              );
              if (name == null || name.isEmpty || !mounted) {
                return;
              }
              final actions = ref.read(libraryActionsProvider);
              final newListId = await actions.createReadingList(name);
              for (final id in ids) {
                await actions.addComicToReadingList(
                  listId: newListId,
                  comicId: id,
                );
              }
              if (mounted) {
                setState(() => _selectedIds.clear());
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Created "$name" with ${ids.length} comic(s).',
                    ),
                  ),
                );
              }
            },
            child: const Text('New List'),
          ),
        ],
      ),
    );
  }

  Future<void> _handleRescan({bool silent = false}) async {
    if (widget.onRescan != null) {
      widget.onRescan!();
      return;
    }
    if (!conn.isBrowserOnline()) {
      if (!silent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Offline — scanning paused until you reconnect.'),
          ),
        );
      }
      return;
    }
    setState(() => _rescanning = true);
    ref.read(globalScanStateProvider.notifier).state = GlobalScanState.scanning;
    try {
      Directory? coversDir;
      Directory? tempDir;
      try {
        final docs = await getApplicationDocumentsDirectory();
        coversDir = Directory(p.join(docs.path, 'covers'));
        final cache = await getTemporaryDirectory();
        tempDir = Directory(p.join(cache.path, 'scan_tmp'));
      } on Object {
        coversDir = null;
        tempDir = null;
      }
      if (!conn.isBrowserOnline()) {
        return;
      }
      final session = ref.read(authControllerProvider);
      if (silent && kIsWeb && session?.hasValidCachedGoogleToken != true) {
        return;
      }
      final driveClient = session?.isGoogleLinked == true
          ? GoogleDriveFolderClient(
              accessTokenProvider: () => ref
                  .read(authControllerProvider.notifier)
                  .requireGoogleAccessToken(interactive: !silent),
              onUnauthorized: () => ref
                  .read(authControllerProvider.notifier)
                  .clearCachedGoogleAccessToken(),
            )
          : null;
      final result = await ref.read(libraryActionsProvider).rescanAllSources(
            coversDirectory: coversDir,
            tempDirectory: tempDir,
            googleDriveClient: driveClient,
            isOnline: conn.isBrowserOnline,
            shouldSkipComic: (comicId) =>
                ref.read(activeReaderComicIdProvider) == comicId,
            onScanningChanged: (comicId, isScanning) {
              if (!mounted) {
                return;
              }
              ref.read(scanningComicIdsProvider.notifier).update((s) {
                final next = {...s};
                if (isScanning) {
                  next.add(comicId);
                } else {
                  next.remove(comicId);
                }
                return next;
              });
            },
            onScanStageChanged: (comicId, stage) {
              if (!mounted) {
                return;
              }
              ref.read(scanStatusProvider.notifier).update((m) {
                final next = {...m};
                if (stage == null) {
                  next.remove(comicId);
                } else {
                  next[comicId] = stage;
                }
                return next;
              });
            },
          );
      if (mounted && conn.isBrowserOnline() && !silent) {
        final detail = result.errors.isNotEmpty
            ? '\n${result.errors.take(2).join('\n')}'
            : '';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: Duration(seconds: result.errors.isNotEmpty ? 6 : 3),
            content: Text(
              'Scan complete: ${result.addedOrUpdatedCount} found, '
              '${result.markedMissingCount} missing'
              '${result.errors.isNotEmpty ? ' (${result.errors.length} errors)' : ''}.$detail',
            ),
          ),
        );
      }
    } on Object catch (e) {
      if (mounted && conn.isBrowserOnline() && !silent) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Rescan failed: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _rescanning = false);
      }
      ref.read(globalScanStateProvider.notifier).state = conn.isBrowserOnline()
          ? GlobalScanState.complete
          : GlobalScanState.idle;
    }
  }

  Future<void> _showCreateListDialog() async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _NameInputDialog(
        title: 'New Reading List',
        label: 'List name',
        actionLabel: 'Create',
      ),
    );
    if (name == null || name.isEmpty || !mounted) {
      return;
    }
    await ref.read(libraryActionsProvider).createReadingList(name);
  }

  @override
  Widget build(BuildContext context) {
    final comicsAsync = ref.watch(comicsStreamProvider);
    final listsAsync = ref.watch(readingListsStreamProvider);
    final queueAsync = ref.watch(currentQueueStreamProvider);
    final isTablet =
        MediaQuery.sizeOf(context).width >= PanelPopTheme.tabletBreakpoint;
    final columns = isTablet ? 4 : 3;
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7);

    final allComics = comicsAsync.valueOrNull ?? const <Comic>[];
    final allLists = listsAsync.valueOrNull ?? const <ReadingList>[];
    final allQueue = queueAsync.valueOrNull ?? const <Comic>[];
    final listComicIds =
        ref.watch(readingListComicIdsProvider).valueOrNull ??
            const <int, Set<int>>{};
    final downloadingIds = ref.watch(downloadingComicIdsProvider);
    final scanningIds = ref.watch(scanningComicIdsProvider);
    final globalScanState = ref.watch(globalScanStateProvider);
    final queuedDownloadIds = ref.watch(queuedDownloadIdsProvider).toSet();
    final cachedIds =
        ref.watch(cachedComicIdsProvider).valueOrNull ?? const <int>{};
    final isOnline = ref.watch(isOnlineProvider) && _isOnline;

    // In offline mode, show ONLY downloaded items (comics, queue, lists) —
    // never undownloaded or greyed-out items.
    final comics = isOnline
        ? allComics
        : allComics.where((c) => cachedIds.contains(c.id)).toList();
    final lists = isOnline
        ? allLists
        : allLists
            .where(
              (l) => listComicIds[l.id]?.any(cachedIds.contains) == true,
            )
            .toList();
    final queueCount = isOnline
        ? allQueue.length
        : allQueue.where((c) => cachedIds.contains(c.id)).length;
    final reading =
        comics.where((c) => c.currentPage > 0 && !c.isMissing).toList();
    final currentlyDownloading = isOnline
        ? comics
            .where(
              (c) =>
                  downloadingIds.contains(c.id) ||
                  queuedDownloadIds.contains(c.id),
            )
            .toList()
        : const <Comic>[];
    final downloaded = comics
        .where(
          (c) =>
              cachedIds.contains(c.id) &&
              (!isOnline ||
                  (!downloadingIds.contains(c.id) &&
                      !queuedDownloadIds.contains(c.id))),
        )
        .toList();
    final currentlyScanning = isOnline
        ? comics.where((c) => scanningIds.contains(c.id)).toList()
        : const <Comic>[];
    final toBeScanned = isOnline
        ? comics
            .where(
              (c) =>
                  !c.scanCompleted &&
                  !c.isMissing &&
                  !scanningIds.contains(c.id),
            )
            .toList()
        : const <Comic>[];
    final activeItems = isOnline
        ? comics.where((c) => c.scanCompleted || c.isMissing).toList()
        : downloaded;

    Widget buildSectionHeader(
      String title, {
      String? countLabel,
      Widget? trailing,
    }) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            title,
            style: PanelPopTheme.display(isTablet ? 28 : 23),
          ),
          if (trailing != null)
            trailing
          else if (countLabel != null)
            Text(
              countLabel,
              style: PanelPopTheme.mono(11, color: muted),
            ),
        ],
      );
    }

    Widget buildComicCard(Comic comic) {
      final isSelected = _selectedIds.contains(comic.id);
      return _LiveComicCard(
        comic: comic,
        isSelected: isSelected,
        isDownloading: downloadingIds.contains(comic.id),
        isScanning: _isOnline && scanningIds.contains(comic.id),
        isDownloadQueued: queuedDownloadIds.contains(comic.id),
        isDownloaded: cachedIds.contains(comic.id),
        onTap: () async {
          if (_selectedIds.isNotEmpty) {
            _toggleSelected(comic.id);
          } else if (_queueSelectMode) {
            await ref
                .read(libraryActionsProvider)
                .addToCurrentQueue(comic.id);
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  duration: const Duration(seconds: 1),
                  content: Text(
                    'Queued "${comic.title}" — downloading...',
                  ),
                ),
              );
              downloadComicsOffline(context, ref, [comic]);
            }
          } else {
            context.push('/comic/${comic.id}');
          }
        },
        onLongPress: () => _toggleSelected(comic.id),
      );
    }

    Widget buildHorizontalCarousel(List<Comic> items) {
      return SizedBox(
        height: isTablet ? 280 : 240,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: items.length,
          separatorBuilder: (_, __) => const SizedBox(width: 12),
          itemBuilder: (context, index) {
            return SizedBox(
              width: isTablet ? 175 : 155,
              child: buildComicCard(items[index]),
            );
          },
        ),
      );
    }

    return Scaffold(
      appBar: _selectedIds.isNotEmpty
          ? AppBar(
              automaticallyImplyLeading: false,
              title: Text(
                '${_selectedIds.length} SELECTED',
                style: PanelPopTheme.display(22),
              ),
              actions: [
                TextButton.icon(
                  onPressed: _addSelectedToQueue,
                  icon: const Icon(Icons.queue_play_next, size: 18),
                  label: const Text('Queue'),
                ),
                TextButton.icon(
                  onPressed: _showAddSelectedToListDialog,
                  icon: const Icon(Icons.playlist_add, size: 18),
                  label: const Text('List'),
                ),
                IconButton(
                  tooltip: 'Deselect All',
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => _selectedIds.clear()),
                ),
              ],
            )
          : AppBar(
              automaticallyImplyLeading: false,
              title: const SkaldfoldLogo(size: 30),
              actions: [
          IconButton(
            tooltip: _queueSelectMode
                ? 'Exit Queue Selection Mode'
                : 'Queue Selection Mode',
            style: _queueSelectMode
                ? IconButton.styleFrom(
                    backgroundColor: PanelPopTheme.tangerinePop,
                    foregroundColor: Colors.black87,
                  )
                : null,
            icon: Icon(
              _queueSelectMode
                  ? Icons.playlist_add_check
                  : Icons.playlist_add_check_outlined,
            ),
            onPressed: () {
              setState(() => _queueSelectMode = !_queueSelectMode);
            },
          ),
          IconButton(
            tooltip: 'Downloads',
            icon: const Icon(Icons.download_for_offline_outlined),
            onPressed: () => context.push('/downloads'),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: InkWell(
              onTap: () => context.push('/queue'),
              borderRadius: BorderRadius.circular(999),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: Theme.of(context).colorScheme.outlineVariant,
                    width: 1.25,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.queue_play_next, size: 16),
                    const SizedBox(width: 6),
                    Text(
                      'Queue ($queueCount)',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (globalScanState != GlobalScanState.idle)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Tooltip(
                message: globalScanState == GlobalScanState.scanning
                    ? 'Scanning folders...'
                    : 'All folders scanned',
                child: globalScanState == GlobalScanState.scanning
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: PanelPopTheme.tangerinePop,
                        ),
                      )
                    : const Icon(
                        Icons.check_circle,
                        size: 18,
                        color: Colors.greenAccent,
                      ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: const StitchBottomNav(currentIndex: 0),
      body: ListView(
        padding: EdgeInsets.all(isTablet ? 24 : 16),
        children: [
          // 1. Currently Reading
          if (reading.isNotEmpty) ...[
            buildSectionHeader(
              'CURRENTLY READING',
              countLabel: '${reading.length} ACTIVE',
            ),
            const SizedBox(height: 12),
            buildHorizontalCarousel(reading),
            const SizedBox(height: 24),
          ],

          // 2. Currently Downloading
          if (currentlyDownloading.isNotEmpty) ...[
            buildSectionHeader(
              'CURRENTLY DOWNLOADING',
              countLabel: '${currentlyDownloading.length} ITEMS',
            ),
            const SizedBox(height: 12),
            buildHorizontalCarousel(currentlyDownloading),
            const SizedBox(height: 24),
          ],

          // 3. Downloaded
          if (downloaded.isNotEmpty) ...[
            buildSectionHeader(
              'DOWNLOADED',
              countLabel: '${downloaded.length} OFFLINE',
            ),
            const SizedBox(height: 12),
            buildHorizontalCarousel(downloaded),
            const SizedBox(height: 24),
          ],

          // 4. Active Items
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'ACTIVE ITEMS',
                    style: PanelPopTheme.display(isTablet ? 28 : 23),
                  ),
                  Text(
                    'Hold comic to queue',
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                ],
              ),
              InkWell(
                onTap: _rescanning ? null : _handleRescan,
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant,
                      width: 1.25,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _rescanning
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.refresh, size: 16),
                      const SizedBox(width: 6),
                      const Text(
                        'Rescan',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (comics.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    const Icon(Icons.folder_open, size: 38),
                    const SizedBox(height: 10),
                    Text(
                      isOnline
                          ? 'No comics yet'
                          : 'No downloaded comics available offline',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      isOnline
                          ? 'Add a local, Google Drive, or iCloud folder in Settings, then tap Rescan.'
                          : 'Download comics while online to read them here without internet.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: muted),
                    ),
                    const SizedBox(height: 16),
                    StitchPrimaryButton(
                      label: 'Open Settings',
                      icon: Icons.settings_outlined,
                      onPressed: () => context.push('/settings'),
                    ),
                  ],
                ),
              ),
            )
          else if (activeItems.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Comics are being scanned — finished items will appear here.',
                  style: TextStyle(fontSize: 13, color: muted),
                ),
              ),
            )
          else
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: 10,
                mainAxisSpacing: 14,
                childAspectRatio: 0.62,
              ),
              itemCount: activeItems.length,
              itemBuilder: (context, index) =>
                  buildComicCard(activeItems[index]),
            ),
          const SizedBox(height: 24),

          // 5. Reading Lists
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'READING LISTS',
                style: PanelPopTheme.display(isTablet ? 28 : 23),
              ),
              InkWell(
                onTap: _showCreateListDialog,
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: BoxDecoration(
                    color: PanelPopTheme.coralSignOut,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.playlist_add,
                        size: 16,
                        color: PanelPopTheme.onCoralSignOut,
                      ),
                      SizedBox(width: 6),
                      Text(
                        'New List',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: PanelPopTheme.onCoralSignOut,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (lists.isEmpty)
            const Card(
              child: ListTile(
                leading: Icon(Icons.bookmarks_outlined),
                title: Text('No reading lists yet'),
                subtitle: Text('Tap New List to organize your comics.'),
              ),
            )
          else
            for (final list in lists) ...[
              Card(
                child: ListTile(
                  title: Text(
                    list.name,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/list/${list.id}'),
                ),
              ),
              const SizedBox(height: 10),
            ],

          // 6. Currently Scanning
          if (currentlyScanning.isNotEmpty) ...[
            const SizedBox(height: 24),
            buildSectionHeader(
              'CURRENTLY SCANNING',
              countLabel: '${currentlyScanning.length} ACTIVE',
            ),
            const SizedBox(height: 12),
            buildHorizontalCarousel(currentlyScanning),
          ],

          // 7. To Be Scanned
          if (toBeScanned.isNotEmpty) ...[
            const SizedBox(height: 24),
            buildSectionHeader(
              'TO BE SCANNED',
              countLabel: '${toBeScanned.length} PENDING',
            ),
            const SizedBox(height: 12),
            buildHorizontalCarousel(toBeScanned),
          ],
        ],
      ),
    );
  }
}

class _NameInputDialog extends StatefulWidget {
  const _NameInputDialog({
    required this.title,
    required this.label,
    required this.actionLabel,
  });

  final String title;
  final String label;
  final String actionLabel;

  @override
  State<_NameInputDialog> createState() => _NameInputDialogState();
}

class _NameInputDialogState extends State<_NameInputDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        decoration: InputDecoration(labelText: widget.label),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          child: Text(widget.actionLabel),
        ),
      ],
    );
  }
}

/// Scopes download progress and scan stage rebuilds to a single [ComicCard]
/// so background ticks never repaint all 7 Home screen sections.
class _LiveComicCard extends ConsumerWidget {
  const _LiveComicCard({
    required this.comic,
    required this.isSelected,
    required this.isDownloading,
    required this.isScanning,
    required this.isDownloadQueued,
    required this.isDownloaded,
    required this.onTap,
    required this.onLongPress,
  });

  final Comic comic;
  final bool isSelected;
  final bool isDownloading;
  final bool isScanning;
  final bool isDownloadQueued;
  final bool isDownloaded;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloadProgress = isDownloading
        ? ref.watch(downloadProgressProvider.select((m) => m[comic.id]))
        : null;
    final scanStage = isScanning
        ? ref.watch(scanStatusProvider.select((m) => m[comic.id]))
        : null;
    return ComicCard(
      title: comic.title,
      progress: comicProgress(comic),
      isMissing: comic.isMissing,
      isSelected: isSelected,
      isDownloading: isDownloading,
      downloadProgress: downloadProgress,
      isScanning: isScanning,
      scanStage: scanStage,
      isDownloadQueued: isDownloadQueued,
      isDownloaded: isDownloaded,
      coverWidget: buildCoverWidget(comic),
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }
}
