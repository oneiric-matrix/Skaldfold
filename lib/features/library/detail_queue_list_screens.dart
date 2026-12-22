import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skaldfold/core/state/library_providers.dart';
import 'package:skaldfold/core/widgets/comic_card.dart';
import 'package:skaldfold/data/db/app_database.dart';
import 'package:skaldfold/features/library/home_screen.dart';

class ComicDetailScreen extends ConsumerWidget {
  const ComicDetailScreen({super.key, required this.comicId});

  final String comicId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = int.tryParse(comicId);
    final comics = ref.watch(comicsStreamProvider).valueOrNull ?? const <Comic>[];
    final comic = comics.where((c) => c.id == id).firstOrNull;

    if (comic == null) {
      return Scaffold(
        appBar: AppBar(
          leading: BackButton(
            onPressed: () =>
                context.canPop() ? context.pop() : context.go('/home'),
          ),
          title: const Text('Comic Detail'),
        ),
        body: const Center(child: Text('Comic not found.')),
      );
    }

    return Scaffold(
      appBar: AppBar(
        leading: BackButton(
          onPressed: () => context.canPop() ? context.pop() : context.go('/home'),
        ),
        title: Text(comic.title),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          SizedBox(
            height: 280,
            child: Center(
              child: SizedBox(
                width: 190,
                child: ComicCard(
                  title: '',
                  progress: comicProgress(comic),
                  isMissing: comic.isMissing,
                  coverWidget: buildCoverWidget(comic),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            comic.title,
            style: Theme.of(context)
                .textTheme
                .headlineSmall
                ?.copyWith(fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 6),
          Text('${comic.author ?? 'Unknown author'} • ${comic.pageCount} pages'),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: comic.isMissing
                ? null
                : () => context.push('/reader/${comic.id}'),
            icon: const Icon(Icons.menu_book),
            label: Text(
              comic.currentPage > 0 ? 'Continue Reading' : 'Start Reading',
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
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
            icon: const Icon(Icons.playlist_add),
            label: const Text('Add to Reading List'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: comic.isMissing
                ? null
                : () async {
                    await ref
                        .read(libraryActionsProvider)
                        .addToCurrentQueue(comic.id);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Added "${comic.title}" to queue')),
                      );
                    }
                  },
            icon: const Icon(Icons.queue_play_next),
            label: const Text('Add to Current Queue'),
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
    final queue =
        ref.watch(currentQueueStreamProvider).valueOrNull ?? const <Comic>[];

    return Scaffold(
      appBar: AppBar(
        leading: BackButton(
          onPressed: () => context.canPop() ? context.pop() : context.go('/home'),
        ),
        title: const Text('Current Queue'),
      ),
      body: queue.isEmpty
          ? const Center(
              child: Text('Your reading queue is empty.'),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                FilledButton.icon(
                  onPressed: () => context.push('/reader/${queue.first.id}'),
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Continue Reading'),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () async {
                    final listId = await ref
                        .read(libraryActionsProvider)
                        .convertQueueToReadingList('Queue List');
                    if (context.mounted) {
                      context.push('/list/$listId');
                    }
                  },
                  icon: const Icon(Icons.bookmark_add_outlined),
                  label: const Text('Convert to Reading List'),
                ),
                const SizedBox(height: 16),
                for (final comic in queue)
                  Card(
                    child: ListTile(
                      title: Text(comic.title),
                      subtitle:
                          LinearProgressIndicator(value: comicProgress(comic)),
                      enabled: !comic.isMissing,
                      onTap: comic.isMissing
                          ? null
                          : () => context.push('/comic/${comic.id}'),
                    ),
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
    final items = numericId == null
        ? const <Comic>[]
        : (ref.watch(readingListItemsProvider(numericId)).valueOrNull ??
            const <Comic>[]);

    return Scaffold(
      appBar: AppBar(
        leading: BackButton(
          onPressed: () => context.canPop() ? context.pop() : context.go('/home'),
        ),
        title: const Text('Reading List'),
      ),
      body: items.isEmpty
          ? const Center(child: Text('No comics in this reading list yet.'))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                FilledButton.icon(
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
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Start Reading List'),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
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
                  icon: const Icon(Icons.queue_play_next),
                  label: const Text('Make Current Queue'),
                ),
                const SizedBox(height: 16),
                for (final comic in items)
                  Card(
                    child: ListTile(
                      title: Text(comic.title),
                      subtitle: Text('${comic.pageCount} pages'),
                      enabled: !comic.isMissing,
                      onTap: comic.isMissing
                          ? null
                          : () => context.push('/comic/${comic.id}'),
                    ),
                  ),
              ],
            ),
    );
  }
}
