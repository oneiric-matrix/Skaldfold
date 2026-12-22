import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skaldfold/core/theme/panel_pop_theme.dart';
import 'package:skaldfold/core/widgets/comic_card.dart';
import 'package:skaldfold/core/widgets/skaldfold_logo.dart';

/// Lightweight UI model for displaying a comic entry on library surfaces.
class ComicSummary {
  const ComicSummary({
    required this.id,
    required this.title,
    required this.author,
    required this.pageCount,
    this.currentPage = 0,
    this.isMissing = false,
  });

  final String id;
  final String title;
  final String author;
  final int pageCount;
  final int currentPage;
  final bool isMissing;

  double get progress =>
      pageCount <= 0 ? 0.0 : (currentPage / pageCount).clamp(0.0, 1.0);
}

final sampleLibraryProvider = Provider<List<ComicSummary>>(
  (ref) => const [
    ComicSummary(
      id: '1',
      title: 'Rune Keepers #1',
      author: 'Eirik Skald',
      pageCount: 28,
      currentPage: 14,
    ),
    ComicSummary(
      id: '2',
      title: 'Hollow Creek',
      author: 'Unknown',
      pageCount: 32,
      currentPage: 8,
      isMissing: true,
    ),
    ComicSummary(
      id: '3',
      title: 'Iron Saga #4',
      author: 'Freya Lind',
      pageCount: 24,
      currentPage: 0,
    ),
  ],
);

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key, this.onRescan});

  final VoidCallback? onRescan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final comics = ref.watch(sampleLibraryProvider);
    final reading =
        comics.where((c) => c.currentPage > 0 && !c.isMissing).toList();
    final isTablet =
        MediaQuery.sizeOf(context).width >= PanelPopTheme.tabletBreakpoint;
    final columns = isTablet ? 4 : 2;

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: const SkaldfoldLogo(size: 30),
        actions: [
          IconButton(
            tooltip: 'Current Queue',
            icon: const Icon(Icons.queue_play_next),
            onPressed: () => context.push('/queue'),
          ),
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push('/settings'),
          ),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.all(isTablet ? 24 : 16),
        children: [
          if (reading.isNotEmpty) ...[
            Text(
              'Currently Reading',
              style: Theme.of(context)
                  .textTheme
                  .titleLarge
                  ?.copyWith(fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: isTablet ? 260 : 210,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: reading.length,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (context, index) {
                  final comic = reading[index];
                  return SizedBox(
                    width: isTablet ? 160 : 130,
                    child: ComicCard(
                      title: comic.title,
                      progress: comic.progress,
                      isMissing: comic.isMissing,
                      onTap: () => context.push('/comic/${comic.id}'),
                      onLongPress: () => _showQuickAddSheet(context, comic),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 24),
          ],
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Library',
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.w900),
              ),
              OutlinedButton.icon(
                onPressed: onRescan ??
                    () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Rescanning linked folders...'),
                        ),
                      );
                    },
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Rescan'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: 12,
              mainAxisSpacing: 16,
              childAspectRatio: 0.68,
            ),
            itemCount: comics.length,
            itemBuilder: (context, index) {
              final comic = comics[index];
              return ComicCard(
                title: comic.title,
                progress: comic.progress,
                isMissing: comic.isMissing,
                onTap: () => context.push('/comic/${comic.id}'),
                onLongPress: () => _showQuickAddSheet(context, comic),
              );
            },
          ),
          const SizedBox(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Reading Lists',
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.w900),
              ),
              TextButton.icon(
                onPressed: () => context.push('/list/new'),
                icon: const Icon(Icons.add),
                label: const Text('New List'),
              ),
            ],
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.bookmarks_outlined),
              title: const Text('Weekend Picks'),
              subtitle: const Text('2 comics'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/list/weekend-picks'),
            ),
          ),
        ],
      ),
    );
  }

  void _showQuickAddSheet(BuildContext context, ComicSummary comic) {
    showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.queue_play_next),
              title: Text('Add "${comic.title}" to Current Queue'),
              onTap: () => Navigator.pop(context),
            ),
            ListTile(
              leading: const Icon(Icons.playlist_add),
              title: const Text('Add to Reading List'),
              onTap: () => Navigator.pop(context),
            ),
          ],
        ),
      ),
    );
  }
}
