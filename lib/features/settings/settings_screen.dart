import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:skaldfold/core/auth/auth_service.dart';
import 'package:skaldfold/core/cloud/cloud_source.dart';
import 'package:skaldfold/core/cloud/google_drive_client.dart';
import 'package:skaldfold/core/permissions/storage_permissions.dart';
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
    final session = ref.watch(authControllerProvider);
    final themeMode = ref.watch(themeModeProvider);
    final isDark = themeMode == ThemeMode.dark;
    final cacheLimitMb = ref.watch(lruCacheLimitMbProvider);

    return Scaffold(
      appBar: AppBar(
        leading: BackButton(
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/home'),
        ),
        title: const Text('Settings'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text(session?.username ?? 'Not signed in'),
              subtitle: Text(
                session == null
                    ? 'Sign in to manage account'
                    : '${session.email} (${session.provider.name})',
              ),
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
                  onTap: () => _showChangePasswordDialog(context, ref),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.g_mobiledata),
                  title: Text(
                    session?.isGoogleLinked == true
                        ? 'Google Account Linked'
                        : 'Link Google Account',
                  ),
                  onTap: () async {
                    try {
                      await ref
                          .read(authControllerProvider.notifier)
                          .signInWithGoogle();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Google account linked.'),
                          ),
                        );
                      }
                    } on Object catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('$e')),
                        );
                      }
                    }
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.apple),
                  title: const Text('Link Apple Account'),
                  onTap: () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Sign in with Apple requires iOS/iPadOS with a paid Apple Developer membership.',
                        ),
                      ),
                    );
                  },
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
                  onTap: () => _openGoogleDriveBrowser(context, ref),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.cloud_circle_outlined),
                  title: const Text('Add iCloud Drive Folder'),
                  onTap: () => _pickIcloudFolder(context, ref),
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
            onPressed: () async {
              await ref.read(authControllerProvider.notifier).signOut();
            },
            icon: const Icon(Icons.logout),
            label: const Text('Sign Out'),
          ),
        ],
      ),
    );
  }

  Future<void> _showChangePasswordDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (_) => const _ChangePasswordDialog(),
    );
    if (result == null || !context.mounted) {
      return;
    }
    try {
      await ref.read(authControllerProvider.notifier).changePassword(
            currentPassword: result.$1,
            newPassword: result.$2,
          );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Password updated.')),
        );
      }
    } on Object catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e')),
        );
      }
    }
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

    Directory? coversDir;
    try {
      final docs = await getApplicationDocumentsDirectory();
      coversDir = Directory(p.join(docs.path, 'covers'));
    } on Object {
      coversDir = null;
    }
    final res = await ref
        .read(libraryActionsProvider)
        .rescanAllLocalSources(coversDirectory: coversDir);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Added folder: $path (${res.addedOrUpdatedCount} comics found)',
          ),
        ),
      );
    }
  }

  Future<void> _openGoogleDriveBrowser(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final session = ref.read(authControllerProvider);
    if (session?.isGoogleLinked != true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Link your Google account first to browse Drive.'),
        ),
      );
      return;
    }
    final selected = await showDialog<CloudEntry>(
      context: context,
      builder: (_) => _GoogleDrivePickerDialog(
        client: GoogleDriveFolderClient(
          accessTokenProvider: () =>
              ref.read(authControllerProvider.notifier).requireGoogleAccessToken(),
        ),
      ),
    );
    if (selected == null || !context.mounted) {
      return;
    }
    final db = ref.read(appDatabaseProvider);
    await db.into(db.comicSources).insert(
          ComicSourcesCompanion.insert(
            name: selected.name,
            kind: SourceKind.googleDrive,
            uriOrId: selected.id,
          ),
        );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Added Google Drive folder: ${selected.name}')),
      );
    }
  }

  Future<void> _pickIcloudFolder(BuildContext context, WidgetRef ref) async {
    if (!Platform.isIOS) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('iCloud Drive folders are only available on iOS/iPadOS.'),
        ),
      );
      return;
    }
    final path = await pickLocalFolderPath();
    if (path == null || path.isEmpty || !context.mounted) {
      return;
    }
    final db = ref.read(appDatabaseProvider);
    await db.into(db.comicSources).insert(
          ComicSourcesCompanion.insert(
            name: path.split(RegExp(r'[/\\]')).where((s) => s.isNotEmpty).last,
            kind: SourceKind.iCloud,
            uriOrId: path,
          ),
        );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Added iCloud folder: $path')),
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
  String? _status;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _browseNative() async {
    final granted = await ensureFolderAccessPermission();
    if (!granted) {
      if (mounted) {
        setState(
          () => _status =
              'Storage permission denied. Grant access in system settings or enter path manually.',
        );
      }
      return;
    }
    final picked = await pickLocalFolderPath();
    if (picked != null && mounted) {
      _controller.text = picked;
      setState(() => _status = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add Local Folder'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _controller,
            decoration: const InputDecoration(
              labelText: 'Folder path',
              hintText: '/storage/emulated/0/Comics',
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _browseNative,
            icon: const Icon(Icons.folder_open),
            label: const Text('Browse Device Folders'),
          ),
          if (_status != null) ...[
            const SizedBox(height: 8),
            Text(
              _status!,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ],
        ],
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

class _ChangePasswordDialog extends StatefulWidget {
  const _ChangePasswordDialog();

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  final _current = TextEditingController();
  final _next = TextEditingController();

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Change Password'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _current,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Current password'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _next,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'New password'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, (_current.text, _next.text)),
          child: const Text('Update'),
        ),
      ],
    );
  }
}

class _GoogleDrivePickerDialog extends StatefulWidget {
  const _GoogleDrivePickerDialog({required this.client});

  final GoogleDriveFolderClient client;

  @override
  State<_GoogleDrivePickerDialog> createState() =>
      _GoogleDrivePickerDialogState();
}

class _GoogleDrivePickerDialogState extends State<_GoogleDrivePickerDialog> {
  String _currentFolderId = 'root';
  String _currentFolderName = 'My Drive';
  List<CloudEntry> _folders = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load('root', 'My Drive');
  }

  Future<void> _load(String folderId, String folderName) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final children = await widget.client.listChildren(folderId);
      if (mounted) {
        setState(() {
          _currentFolderId = folderId;
          _currentFolderName = folderName;
          _folders = children.where((c) => c.isFolder).toList();
          _loading = false;
        });
      }
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _error = '$e';
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Drive: $_currentFolderName'),
      content: SizedBox(
        width: 320,
        height: 280,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(child: Text(_error!))
                : _folders.isEmpty
                    ? const Center(child: Text('No subfolders here.'))
                    : ListView.builder(
                        itemCount: _folders.length,
                        itemBuilder: (_, i) {
                          final folder = _folders[i];
                          return ListTile(
                            leading: const Icon(Icons.folder),
                            title: Text(folder.name),
                            onTap: () => _load(folder.id, folder.name),
                          );
                        },
                      ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            CloudEntry(
              id: _currentFolderId,
              name: _currentFolderName,
              isFolder: true,
            ),
          ),
          child: const Text('Select This Folder'),
        ),
      ],
    );
  }
}
