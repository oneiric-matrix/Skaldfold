import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skaldfold/core/state/library_providers.dart';
import 'package:skaldfold/data/db/app_database.dart';

/// App-wide theme mode provider (defaults to **dark mode**).
final themeModeProvider = StateProvider<ThemeMode>((ref) => ThemeMode.dark);

/// User-configurable LRU cache size limit in MB (defaults to 2 GB = 2048 MB).
final lruCacheLimitMbProvider = StateProvider<int>((ref) => 2048);

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final isDark = themeMode == ThemeMode.dark;
    final cacheLimitMb = ref.watch(lruCacheLimitMbProvider);

    return Scaffold(
      appBar: AppBar(
        leading: BackButton(
          onPressed: () => context.canPop() ? context.pop() : context.go('/home'),
        ),
        title: const Text('Settings'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Card(
            child: ListTile(
              leading: Icon(Icons.person_outline),
              title: Text('skald_reader'),
              subtitle: Text('reader@example.com'),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: SwitchListTile(
              secondary: Icon(isDark ? Icons.dark_mode : Icons.light_mode),
              title: const Text('Dark Mode'),
              subtitle: Text(isDark ? 'Dark (Default)' : 'Light'),
              value: isDark,
              onChanged: (value) {
                ref.read(themeModeProvider.notifier).state =
                    value ? ThemeMode.dark : ThemeMode.light;
              },
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'LRU Cache Limit: ${(cacheLimitMb / 1024).toStringAsFixed(1)} GB',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Slider(
                    min: 512,
                    max: 20480,
                    divisions: 39,
                    value: cacheLimitMb.toDouble(),
                    onChanged: (v) {
                      ref.read(lruCacheLimitMbProvider.notifier).state =
                          v.round();
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.lock_outline),
                  title: const Text('Change Password'),
                  onTap: () {},
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.g_mobiledata),
                  title: const Text('Link Google Account'),
                  onTap: () {},
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.apple),
                  title: const Text('Link Apple Account'),
                  onTap: () {},
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.folder_outlined),
                  title: const Text('Add Local Folder (.cbr / .cbz)'),
                  onTap: () => _showAddLocalFolderDialog(context, ref),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.cloud_outlined),
                  title: const Text('Add Google Drive Folder'),
                  onTap: () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Link a Google account to browse Drive folders.'),
                      ),
                    );
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.cloud_circle_outlined),
                  title: const Text('Add iCloud Drive Folder'),
                  onTap: () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Use the Files app picker to add iCloud Drive folders.'),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: const Icon(Icons.sync),
              title: const Text('Sync Now (LAN / Drive)'),
              subtitle: const Text('\$0/mo peer-to-peer & Drive appDataFolder'),
              onTap: () {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Sync check triggered.')),
                );
              },
            ),
          ),
          const SizedBox(height: 20),
          OutlinedButton.icon(
            onPressed: () => context.go('/signin'),
            icon: const Icon(Icons.logout),
            label: const Text('Sign Out'),
          ),
        ],
      ),
    );
  }

  Future<void> _showAddLocalFolderDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final path = await showDialog<String>(
      context: context,
      builder: (_) => const _AddLocalFolderDialog(),
    );
    if (path == null || path.isEmpty || !context.mounted) {
      return;
    }
    final db = ref.read(appDatabaseProvider);
    await db.into(db.comicSources).insert(
          ComicSourcesCompanion.insert(
            name: path.split(RegExp(r'[/\\]')).where((s) => s.isNotEmpty).last,
            kind: SourceKind.local,
            uriOrId: path,
          ),
        );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Added folder: $path')),
      );
    }
  }
}

class _AddLocalFolderDialog extends StatefulWidget {
  const _AddLocalFolderDialog();

  @override
  State<_AddLocalFolderDialog> createState() => _AddLocalFolderDialogState();
}

class _AddLocalFolderDialogState extends State<_AddLocalFolderDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add Local Folder'),
      content: TextField(
        controller: _controller,
        decoration: const InputDecoration(
          labelText: 'Folder path',
          hintText: '/storage/emulated/0/Comics',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          child: const Text('Add'),
        ),
      ],
    );
  }
}
