import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:skaldfold/core/auth/auth_service.dart';
import 'package:skaldfold/core/cloud/cloud_source.dart';
import 'package:skaldfold/core/cloud/google_drive_client.dart';
import 'package:skaldfold/core/permissions/storage_permissions.dart';
import 'package:skaldfold/core/scanner/folder_scanner.dart';
import 'package:skaldfold/core/state/library_providers.dart';
import 'package:skaldfold/core/sync/app_sync_service.dart';
import 'package:skaldfold/core/theme/panel_pop_theme.dart';
import 'package:skaldfold/core/widgets/stitch_ui.dart';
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
    final sources =
        ref.watch(comicSourcesStreamProvider).valueOrNull ?? const <ComicSource>[];
    final comics =
        ref.watch(comicsStreamProvider).valueOrNull ?? const <Comic>[];
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.72);
    final initial = (session?.username.isNotEmpty == true
            ? session!.username[0]
            : 'S')
        .toUpperCase();

    return Scaffold(
      appBar: AppBar(
        leading: const StitchBackButton(),
        centerTitle: true,
        title: Text('SETTINGS', style: PanelPopTheme.display(26)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Profile Card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                children: [
                  Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: PanelPopTheme.tangerinePop,
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          initial,
                          style: PanelPopTheme.display(
                            26,
                            color: const Color(0xFF141B2D),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              session != null
                                  ? '@${session.username}'
                                  : 'Not signed in',
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              session?.email ?? 'Sign in to manage account',
                              style: PanelPopTheme.mono(12, color: muted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  StitchOutlinedButton(
                    icon: Icons.lock_reset,
                    label: 'Change Password',
                    onPressed: () => _showChangePasswordDialog(context, ref),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 22),

          // Appearance
          const Text(
            'Appearance',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Icon(isDark ? Icons.dark_mode_outlined : Icons.light_mode_outlined),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Theme Mode',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          isDark ? 'Dark Mode (Default)' : 'Light Mode',
                          style: TextStyle(fontSize: 12, color: muted),
                        ),
                      ],
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: () {
                      ref.read(themeModeProvider.notifier).state =
                          isDark ? ThemeMode.light : ThemeMode.dark;
                    },
                    icon: const Icon(Icons.contrast, size: 16),
                    label: Text(isDark ? 'Switch to Light' : 'Switch to Dark'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 22),

          // Linked Accounts
          const Text(
            'Linked Accounts',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.mail_outline),
                  title: const Text('Google Account'),
                  trailing: session?.isGoogleLinked == true
                      ? const StitchBadgePill(label: 'Linked')
                      : FilledButton(
                          onPressed: () async {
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
                          child: const Text('Link Google'),
                        ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.sync),
                  title: const Text('Cloud Sync (Drive)'),
                  subtitle: Text(
                    ref.watch(lastSyncedAtProvider) != null
                        ? 'Synced via Google Drive appDataFolder'
                        : 'Sync progress & reading lists across devices',
                  ),
                  trailing: ref.watch(isSyncingProvider)
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : FilledButton(
                          onPressed: () async {
                            try {
                              final updated = await syncWithGoogleDriveAppData(
                                ref,
                                silent: false,
                              );
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      updated > 0
                                          ? 'Sync complete: $updated item(s) updated.'
                                          : 'Sync complete: already up to date.',
                                    ),
                                  ),
                                );
                              }
                            } on Object catch (e) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('Sync failed: $e')),
                                );
                              }
                            }
                          },
                          child: const Text('Sync Now'),
                        ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.phone_iphone),
                  title: const Text('Apple Account'),
                  trailing: FilledButton(
                    onPressed: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Sign in with Apple requires iOS/iPadOS with a paid Apple Developer membership.',
                          ),
                        ),
                      );
                    },
                    child: const Text('Link Apple'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),

          // CBR Comic Folders (shows every linked source!)
          const Text(
            'CBR / CBZ Comic Folders',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Card(
            child: sources.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      'No folders added yet. Tap + Local, + Google Drive, or + iCloud below.',
                      style: TextStyle(fontSize: 13, color: muted),
                    ),
                  )
                : Column(
                    children: [
                      for (var i = 0; i < sources.length; i++) ...[
                        if (i > 0) const Divider(height: 1),
                        _FolderRow(
                          source: sources[i],
                          comicCount: comics
                              .where((c) => c.sourceId == sources[i].id)
                              .length,
                          onRemove: () => ref
                              .read(libraryActionsProvider)
                              .removeSource(sources[i].id),
                        ),
                      ],
                    ],
                  ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _SmallPillButton(
                  label: '+ Local',
                  onTap: () => _showAddLocalFolderDialog(context, ref),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _SmallPillButton(
                  label: '+ Google Drive',
                  onTap: () => _openGoogleDriveBrowser(context, ref),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _SmallPillButton(
                  label: '+ iCloud',
                  onTap: () => _pickIcloudFolder(context, ref),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),

          // Coral-peach Sign Out pill matching Stitch
          SizedBox(
            height: 50,
            child: ElevatedButton.icon(
              onPressed: () async {
                await ref.read(authControllerProvider.notifier).signOut();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: PanelPopTheme.coralSignOut,
                foregroundColor: PanelPopTheme.onCoralSignOut,
                elevation: 0,
                shape: const StadiumBorder(),
                textStyle: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              icon: const Icon(Icons.logout, size: 19),
              label: const Text('Sign Out'),
            ),
          ),
          const SizedBox(height: 20),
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
      final detail = res.errors.isNotEmpty
          ? '\n${res.errors.take(2).join('\n')}'
          : '';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: Duration(seconds: res.errors.isNotEmpty ? 6 : 3),
          content: Text(
            'Added folder: $path (${res.addedOrUpdatedCount} comics found'
            '${res.errors.isNotEmpty ? ', ${res.errors.length} errors' : ''})$detail',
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
          accessTokenProvider: () => ref
              .read(authControllerProvider.notifier)
              .requireGoogleAccessToken(),
          onUnauthorized: () => ref
              .read(authControllerProvider.notifier)
              .clearCachedGoogleAccessToken(),
        ),
      ),
    );
    if (selected == null || !context.mounted) {
      return;
    }
    final db = ref.read(appDatabaseProvider);
    final sourceId = await db.into(db.comicSources).insert(
          ComicSourcesCompanion.insert(
            name: selected.name,
            kind: SourceKind.googleDrive,
            uriOrId: selected.id,
          ),
        );
    final driveClient = GoogleDriveFolderClient(
      accessTokenProvider: () => ref
          .read(authControllerProvider.notifier)
          .requireGoogleAccessToken(),
      onUnauthorized: () => ref
          .read(authControllerProvider.notifier)
          .clearCachedGoogleAccessToken(),
    );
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
    ref.read(globalScanStateProvider.notifier).state = GlobalScanState.scanning;
    ScanResult res;
    try {
      res = await ref.read(libraryActionsProvider).rescanAllSources(
            coversDirectory: coversDir,
            tempDirectory: tempDir,
            googleDriveClient: driveClient,
            onScanningChanged: (comicId, isScanning) {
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
          );
    } finally {
      ref.read(globalScanStateProvider.notifier).state =
          GlobalScanState.complete;
    }
    if (context.mounted) {
      final detail = res.errors.isNotEmpty
          ? '\n${res.errors.take(2).join('\n')}'
          : '';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: Duration(seconds: res.errors.isNotEmpty ? 6 : 3),
          content: Text(
            'Added Google Drive folder: ${selected.name} '
            '(${res.addedOrUpdatedCount} comics found'
            '${res.errors.isNotEmpty ? ', ${res.errors.length} errors' : ''})$detail',
          ),
        ),
      );
    }
    assert(sourceId > 0);
  }

  Future<void> _pickIcloudFolder(BuildContext context, WidgetRef ref) async {
    if (kIsWeb || !Platform.isIOS) {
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

class _FolderRow extends StatelessWidget {
  const _FolderRow({
    required this.source,
    required this.comicCount,
    required this.onRemove,
  });

  final ComicSource source;
  final int comicCount;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.68);
    final label = switch (source.kind) {
      SourceKind.local => 'Local',
      SourceKind.googleDrive => 'Google Drive',
      SourceKind.iCloud => 'iCloud Drive',
    };

    return ListTile(
      leading: Icon(
        source.kind == SourceKind.local
            ? Icons.folder_outlined
            : Icons.cloud_done_outlined,
      ),
      title: Text(
        '$label · ${source.name}',
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
      ),
      subtitle: Text(
        '$comicCount comics synced · ${source.uriOrId}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: PanelPopTheme.mono(11, color: muted),
      ),
      trailing: IconButton(
        tooltip: 'Remove folder',
        icon: const Icon(Icons.delete_outline, size: 20),
        onPressed: onRemove,
      ),
    );
  }
}

class _SmallPillButton extends StatelessWidget {
  const _SmallPillButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainer,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant,
            width: 1.25,
          ),
        ),
        child: Text(
          label,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
        ),
      ),
    );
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
    final isVirtualRoot = _currentFolderId == 'sharedWithMe';
    return AlertDialog(
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Drive: $_currentFolderName'),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: ChoiceChip(
                  label: const Text('My Drive'),
                  selected: _currentFolderId != 'sharedWithMe',
                  onSelected: (_) => _load('root', 'My Drive'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ChoiceChip(
                  label: const Text('Shared with me'),
                  selected: _currentFolderId == 'sharedWithMe',
                  onSelected: (_) => _load('sharedWithMe', 'Shared with me'),
                ),
              ),
            ],
          ),
        ],
      ),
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
          onPressed: isVirtualRoot
              ? null
              : () => Navigator.pop(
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
