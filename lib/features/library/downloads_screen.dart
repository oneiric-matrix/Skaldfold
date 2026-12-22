import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skaldfold/core/cloud/web_comic_store_stub.dart'
    if (dart.library.js_interop) 'package:skaldfold/core/cloud/web_comic_store_web.dart'
    as web_store;
import 'package:skaldfold/core/state/library_providers.dart';
import 'package:skaldfold/core/theme/panel_pop_theme.dart';
import 'package:skaldfold/core/widgets/comic_card.dart';
import 'package:skaldfold/core/widgets/stitch_ui.dart';
import 'package:skaldfold/data/db/app_database.dart';
import 'package:skaldfold/features/library/home_screen.dart';

/// Reactive stream of all `cachedFiles` entries for size display & management.
final cachedFilesStreamProvider = StreamProvider<List<CachedFile>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return db.select(db.cachedFiles).watch();
});

String _formatBytes(int bytes) {
  if (bytes <= 0) {
    return '0 B';
  }
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

Future<void> _deleteCachedComic(WidgetRef ref, CachedFile entry) async {
  if (kIsWeb) {
    await web_store.deleteWebArchive(entry.comicId);
  } else {
    final file = File(entry.localPath);
    if (await file.exists()) {
      await file.delete();
    }
  }
  final db = ref.read(appDatabaseProvider);
  await (db.delete(db.cachedFiles)
        ..where((t) => t.comicId.equals(entry.comicId)))
      .go();
}

/// Offline / Downloaded Library screen displaying downloaded queues, reading
/// lists, and individual comics with one-tap Open and Delete actions.
class DownloadsScreen extends ConsumerWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cachedFiles =
        ref.watch(cachedFilesStreamProvider).valueOrNull ?? const <CachedFile>[];
    final comics = ref.watch(comicsStreamProvider).valueOrNull ?? const <Comic>[];
    final queue =
        ref.watch(currentQueueStreamProvider).valueOrNull ?? const <Comic>[];
    final lists =
        ref.watch(readingListsStreamProvider).valueOrNull ?? const <ReadingList>[];
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7);

    final cachedById = {for (final f in cachedFiles) f.comicId: f};
    final downloadedComics =
        comics.where((c) => cachedById.containsKey(c.id)).toList();
    final totalBytes =
        cachedFiles.fold<int>(0, (sum, entry) => sum + entry.sizeBytes);
    final downloadedQueue =
        queue.where((c) => cachedById.containsKey(c.id)).toList();

    return Scaffold(
      appBar: AppBar(
        leading: const StitchBackButton(),
        centerTitle: true,
        title: Text('DOWNLOADS', style: PanelPopTheme.display(26)),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: StitchBadgePill(
              label: _formatBytes(totalBytes),
              highlighted: totalBytes > 0,
            ),
          ),
        ],
      ),
      body: downloadedComics.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No offline comics downloaded yet.\nTap Download on any comic, queue, or reading list.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (downloadedQueue.isNotEmpty) ...[
                  const Text(
                    'Downloaded Queue',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.queue_play_next),
                      title: const Text(
                        'Current Queue',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        '${downloadedQueue.length} of ${queue.length} issue(s) available offline',
                        style: PanelPopTheme.mono(11, color: muted),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Delete downloaded queue',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () async {
                              for (final comic in downloadedQueue) {
                                final entry = cachedById[comic.id];
                                if (entry != null) {
                                  await _deleteCachedComic(ref, entry);
                                }
                              }
                            },
                          ),
                          const Icon(Icons.chevron_right),
                        ],
                      ),
                      onTap: () => context.push('/queue'),
                    ),
                  ),
                  const SizedBox(height: 22),
                ],
                if (lists.isNotEmpty) ...[
                  const Text(
                    'Reading Lists',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  for (final list in lists) ...[
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.library_books_outlined),
                        title: Text(
                          list.name,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          'Tap to open reading list',
                          style: PanelPopTheme.mono(11, color: muted),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => context.push('/list/${list.id}'),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  const SizedBox(height: 14),
                ],
                const Text(
                  'Downloaded Comics',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                for (final comic in downloadedComics) ...[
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
                        '${_formatBytes(cachedById[comic.id]?.sizeBytes ?? 0)} · Page ${comic.currentPage + 1}',
                        style: PanelPopTheme.mono(11, color: muted),
                      ),
                      trailing: IconButton(
                        tooltip: 'Remove download',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          final entry = cachedById[comic.id];
                          if (entry != null) {
                            await _deleteCachedComic(ref, entry);
                          }
                        },
                      ),
                      onTap: () => context.push('/comic/${comic.id}'),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                const SizedBox(height: 10),
                StitchOutlinedButton(
                  icon: Icons.delete_sweep_outlined,
                  label: 'Clear All Downloads (${_formatBytes(totalBytes)})',
                  onPressed: () async {
                    for (final entry in cachedFiles) {
                      await _deleteCachedComic(ref, entry);
                    }
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Cleared all downloaded comics.'),
                        ),
                      );
                    }
                  },
                ),
              ],
            ),
    );
  }
}
