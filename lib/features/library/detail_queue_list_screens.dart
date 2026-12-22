import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skaldfold/core/widgets/comic_card.dart';
import 'package:skaldfold/features/library/home_screen.dart';

class ComicDetailScreen extends ConsumerWidget {
  const ComicDetailScreen({super.key, required this.comicId});

  final String comicId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final comics = ref.watch(sampleLibraryProvider);
    final comic = comics.firstWhere(
      (c) => c.id == comicId,
      orElse: () => comics.first,
    );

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
                  progress: comic.progress,
                  isMissing: comic.isMissing,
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
          Text('${comic.author} • ${comic.pageCount} pages'),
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
            onPressed: comic.isMissing ? null : () {},
            icon: const Icon(Icons.playlist_add),
            label: const Text('Add to Reading List'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: comic.isMissing ? null : () {},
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
    final comics = ref.watch(sampleLibraryProvider);
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(
          onPressed: () => context.canPop() ? context.pop() : context.go('/home'),
        ),
        title: const Text('Current Queue'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          FilledButton.icon(
            onPressed: () => context.push('/reader/${comics.first.id}'),
            icon: const Icon(Icons.play_arrow),
            label: const Text('Continue Reading'),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () {},
            icon: const Icon(Icons.bookmark_add_outlined),
            label: const Text('Convert to Reading List'),
          ),
          const SizedBox(height: 16),
          for (final comic in comics)
            Card(
              child: ListTile(
                title: Text(comic.title),
                subtitle: LinearProgressIndicator(value: comic.progress),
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

class ReadingListScreen extends ConsumerWidget {
  const ReadingListScreen({super.key, required this.listId});

  final String listId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final comics = ref.watch(sampleLibraryProvider);
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(
          onPressed: () => context.canPop() ? context.pop() : context.go('/home'),
        ),
        title: Text(listId == 'new' ? 'New Reading List' : 'Reading List'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          FilledButton.icon(
            onPressed: () => context.push('/reader/${comics.first.id}'),
            icon: const Icon(Icons.play_arrow),
            label: const Text('Start Reading List'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () {},
            icon: const Icon(Icons.queue_play_next),
            label: const Text('Make Current Queue'),
          ),
          const SizedBox(height: 16),
          for (final comic in comics)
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
