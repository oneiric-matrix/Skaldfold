import 'dart:io';

import 'package:drift/drift.dart' hide Column;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:skaldfold/core/archive/comic_archive.dart';
import 'package:skaldfold/core/archive/web_cbr_archive_stub.dart'
    if (dart.library.js_interop) 'package:skaldfold/core/archive/web_cbr_archive_web.dart'
    as web_cbr;
import 'package:skaldfold/core/auth/auth_service.dart';
import 'package:skaldfold/core/cloud/cloud_source.dart';
import 'package:skaldfold/core/cloud/google_drive_client.dart';
import 'package:skaldfold/core/cloud/web_comic_store_stub.dart'
    if (dart.library.js_interop) 'package:skaldfold/core/cloud/web_comic_store_web.dart'
    as web_store;
import 'package:skaldfold/core/state/library_providers.dart';
import 'package:skaldfold/core/theme/panel_pop_theme.dart';
import 'package:skaldfold/data/db/app_database.dart';
import 'package:skaldfold/features/reader/reader_layout.dart';
import 'package:skaldfold/features/settings/settings_screen.dart';

/// Full comic reader supporting LTR/RTL paging, optional iPad landscape
/// dual-page spreads, pinch-to-zoom (locking swipe while zoomed),
/// single-tap overlay toggle, and real `.cbz`/`.cbr` archive page loading.
class ReaderScreen extends ConsumerStatefulWidget {
  const ReaderScreen({
    super.key,
    required this.comicId,
    this.pageCount = 0,
    this.initialPage = 0,
    this.initialRtl = false,
  });

  final String comicId;
  final int pageCount;
  final int initialPage;
  final bool initialRtl;

  @override
  ConsumerState<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends ConsumerState<ReaderScreen> {
  final TransformationController _zoomController = TransformationController();
  late PageController _pageController;
  late bool _isRtl;
  bool _dualPageEnabled = true;
  bool _showOverlay = true;
  bool _isZoomed = false;
  late int _currentPage;

  ComicArchive? _archive;
  List<String> _pageEntries = const [];
  static const int _kMaxCachedPages = 8;
  final Map<int, Uint8List> _pageCache = {};
  Future<void> _extractQueue = Future<void>.value();
  late int _effectivePageCount;
  String? _loadError;
  String? _statusMessage;
  int? _activeReaderComicId;
  StateController<int?>? _activeReaderNotifier;

  @override
  void initState() {
    super.initState();
    _isRtl = widget.initialRtl;
    _effectivePageCount = widget.pageCount;
    _currentPage = widget.initialPage.clamp(
      0,
      widget.pageCount > 0 ? widget.pageCount - 1 : 0,
    );
    _pageController = PageController(initialPage: _currentPage);
    _zoomController.addListener(_onZoomChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final numericId = int.tryParse(widget.comicId);
      if (numericId != null) {
        _activeReaderComicId = numericId;
        _activeReaderNotifier =
            ref.read(activeReaderComicIdProvider.notifier);
        _activeReaderNotifier!.state = numericId;
      }
      _loadComicArchive();
    });
  }

  Future<void> _loadComicArchive() async {
    final numericId = int.tryParse(widget.comicId);
    if (numericId == null) {
      return;
    }
    try {
      final db = ref.read(appDatabaseProvider);
      final comic = await (db.select(db.comics)
            ..where((t) => t.id.equals(numericId)))
          .getSingleOrNull();
      if (comic == null) {
        return;
      }
      final source = await (db.select(db.comicSources)
            ..where((t) => t.id.equals(comic.sourceId)))
          .getSingleOrNull();
      if (kIsWeb) {
        if (mounted) {
          setState(
            () => _statusMessage = 'Loading comic from offline cache...',
          );
        }
        Uint8List? bytes = await web_store.readWebArchive(comic.id);
        if (bytes == null || bytes.isEmpty) {
          if (source?.kind != SourceKind.googleDrive) {
            if (mounted) {
              setState(
                () => _loadError =
                    'This comic is not cached offline in your browser yet.',
              );
            }
            return;
          }
          if (mounted) {
            setState(
              () => _statusMessage = 'Downloading comic from Google Drive...',
            );
          }
          var token = await ref
              .read(authControllerProvider.notifier)
              .requireGoogleAccessToken();
          final uri = Uri.https(
            'www.googleapis.com',
            '/drive/v3/files/${comic.relativePathOrId}',
            {'alt': 'media', 'supportsAllDrives': 'true'},
          );
          void updateDownloadStatus(double fraction) {
            if (!mounted) {
              return;
            }
            final pct = (fraction * 100).round();
            setState(
              () => _statusMessage =
                  'Downloading comic from Google Drive... $pct%',
            );
          }

          var dlResult = await web_store.downloadWebArchiveToIdb(
            comicId: comic.id,
            url: uri.toString(),
            accessToken: token,
            onProgress: updateDownloadStatus,
          );
          if (dlResult.statusCode == 401) {
            await ref
                .read(authControllerProvider.notifier)
                .clearCachedGoogleAccessToken();
            token = await ref
                .read(authControllerProvider.notifier)
                .requireGoogleAccessToken(
                  forceRefresh: true,
                  interactive: true,
                );
            dlResult = await web_store.downloadWebArchiveToIdb(
              comicId: comic.id,
              url: uri.toString(),
              accessToken: token,
              onProgress: updateDownloadStatus,
            );
          }
          if (!dlResult.ok) {
            throw GoogleDriveApiException(
              dlResult.statusCode,
              'Failed to download comic from Google Drive.',
            );
          }
          await db.into(db.cachedFiles).insertOnConflictUpdate(
                CachedFilesCompanion.insert(
                  comicId: Value(comic.id),
                  localPath: 'idb://comic_${comic.id}',
                  sizeBytes: dlResult.sizeBytes,
                  lastOpenedAt: Value(DateTime.now().toUtc()),
                ),
              );
          bytes = await web_store.readWebArchive(comic.id);
          if (bytes == null || bytes.isEmpty) {
            throw StateError('Downloaded comic archive is empty.');
          }
        }

        final format = detectArchiveFormat(comic.title, headerBytes: bytes);
        final webArchive = format == ComicArchiveFormat.cbz
            ? MemoryCbzComicArchive(bytes)
            : web_cbr.createWebCbrArchive(bytes);
        final entries = await webArchive.sortedPageEntries();
        final info = await webArchive.readComicInfo();
        final pageCount = info?.pageCount ?? entries.length;
        final effectiveCount = entries.isNotEmpty ? entries.length : pageCount;
        final resumePage = comic.currentPage.clamp(
          0,
          effectiveCount > 0 ? effectiveCount - 1 : 0,
        );
        String? webCoverPath = comic.coverPath;
        if ((webCoverPath == null || webCoverPath.isEmpty) &&
            entries.isNotEmpty) {
          try {
            final coverBytes = await webArchive.readEntry(entries.first);
            await web_store.saveWebArchive(-comic.id, coverBytes);
            webCoverPath = 'idb://cover_${comic.id}';
          } on Object {
            // Keep reading even if cover caching fails.
          }
        }
        await db.upsertComicFromScan(
          sourceId: source?.id ?? comic.sourceId,
          relativePathOrId: comic.relativePathOrId,
          title: info?.title ?? comic.title,
          author: info?.author ?? comic.author,
          series: info?.series ?? comic.series,
          issueNumber: info?.number ?? comic.issueNumber,
          pageCount: effectiveCount,
          coverPath: webCoverPath,
        );
        if (mounted) {
          setState(() {
            _archive = webArchive;
            _pageEntries = entries;
            _effectivePageCount = effectiveCount;
            _currentPage = resumePage;
            _statusMessage = null;
          });
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || !_pageController.hasClients) {
              return;
            }
            final size = MediaQuery.sizeOf(context);
            final dual = shouldUseDualPage(
              width: size.width,
              height: size.height,
              userEnabled: _dualPageEnabled,
            );
            final spreads =
                buildReaderSpreads(_effectivePageCount, dualPage: dual);
            final targetSpread = spreadIndexForPage(_currentPage, spreads);
            _pageController.jumpToPage(targetSpread);
          });
        }
        return;
      }

      String fullPath;
      if (source == null) {
        return;
      } else if (source.kind == SourceKind.local) {
        fullPath = p.join(source.uriOrId, comic.relativePathOrId);
      } else if (source.kind == SourceKind.googleDrive) {
        if (mounted) {
          setState(
            () => _statusMessage = 'Downloading comic from Google Drive...',
          );
        }
        final docs = await getApplicationDocumentsDirectory();
        final cacheDir = Directory(p.join(docs.path, 'cache'));
        final limitMb = ref.read(lruCacheLimitMbProvider);
        final client = GoogleDriveFolderClient(
          accessTokenProvider: () => ref
              .read(authControllerProvider.notifier)
              .requireGoogleAccessToken(),
          onUnauthorized: () => ref
              .read(authControllerProvider.notifier)
              .clearCachedGoogleAccessToken(),
        );
        final cacheManager = LruCacheManager(
          database: db,
          cacheDirectory: cacheDir,
        );
        final downloaded = await cacheManager.fetchOrGetCached(
          comicId: comic.id,
          remoteFileId: comic.relativePathOrId,
          fileExtension: '.cbz',
          client: client,
          limitBytes: limitMb * 1024 * 1024,
        );
        fullPath = downloaded.path;
      } else {
        fullPath = p.join(source.uriOrId, comic.relativePathOrId);
      }

      if (mounted) {
        setState(() => _statusMessage = 'Opening comic archive...');
      }
      final archive = await openComicArchive(fullPath);
      final entries = await archive.sortedPageEntries();
      final info = await archive.readComicInfo();
      final pageCount = info?.pageCount ?? entries.length;

      String? coverPath = comic.coverPath;
      if (coverPath == null || coverPath.isEmpty) {
        final coverBytes = await archive.readCoverBytes(comicInfo: info);
        if (coverBytes != null) {
          try {
            final docs = await getApplicationDocumentsDirectory();
            final coversDir = Directory(p.join(docs.path, 'covers'));
            await coversDir.create(recursive: true);
            final coverFile = File(
              p.join(coversDir.path, '${source.id}_${comic.id}.img'),
            );
            await coverFile.writeAsBytes(coverBytes);
            coverPath = coverFile.path;
          } on Object {
            // Keep reading even if cover caching fails.
          }
        }
      }

      await db.upsertComicFromScan(
        sourceId: source.id,
        relativePathOrId: comic.relativePathOrId,
        title: info?.title ?? comic.title,
        author: info?.author ?? comic.author,
        series: info?.series ?? comic.series,
        issueNumber: info?.number ?? comic.issueNumber,
        pageCount: pageCount,
        coverPath: coverPath,
      );

      if (!mounted) {
        await archive.close();
        return;
      }
      setState(() {
        _archive = archive;
        _pageEntries = entries;
        _effectivePageCount = entries.isNotEmpty ? entries.length : pageCount;
        _statusMessage = null;
        _currentPage = comic.currentPage.clamp(
          0,
          _effectivePageCount > 0 ? _effectivePageCount - 1 : 0,
        );
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_pageController.hasClients) {
          return;
        }
        final size = MediaQuery.sizeOf(context);
        final dual = shouldUseDualPage(
          width: size.width,
          height: size.height,
          userEnabled: _dualPageEnabled,
        );
        final spreads =
            buildReaderSpreads(_effectivePageCount, dualPage: dual);
        final targetSpread = spreadIndexForPage(_currentPage, spreads);
        _pageController.jumpToPage(targetSpread);
      });
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _statusMessage = null;
          _loadError = '$e';
        });
      }
    }
  }

  void _cachePageBytes(int pageIndex, Uint8List bytes) {
    _pageCache.remove(pageIndex);
    _pageCache[pageIndex] = bytes;
    while (_pageCache.length > _kMaxCachedPages) {
      final oldestKey = _pageCache.keys.firstWhere(
        (k) => (k - _currentPage).abs() > 2,
        orElse: () => _pageCache.keys.first,
      );
      _pageCache.remove(oldestKey);
    }
  }

  void _prefetchAdjacentPages(int anchorPage) {
    for (final offset in const [1, 2]) {
      final target = anchorPage + offset;
      if (target >= 0 &&
          target < _pageEntries.length &&
          !_pageCache.containsKey(target)) {
        _loadPageBytes(target).ignore();
      }
    }
  }

  Future<Uint8List?> _loadPageBytes(int pageIndex) async {
    if (_pageCache.containsKey(pageIndex)) {
      final hit = _pageCache.remove(pageIndex)!;
      _pageCache[pageIndex] = hit;
      return hit;
    }
    final archive = _archive;
    if (archive == null || pageIndex < 0 || pageIndex >= _pageEntries.length) {
      return null;
    }
    // Serialize archive extraction so dual-page landscape mode never collides
    // on a single WASM/RAR extractor instance.
    final previous = _extractQueue;
    Uint8List? bytes;
    final current = previous.then((_) async {
      if (_pageCache.containsKey(pageIndex)) {
        final hit = _pageCache.remove(pageIndex)!;
        _pageCache[pageIndex] = hit;
        bytes = hit;
        return;
      }
      final extracted = await archive.readEntry(_pageEntries[pageIndex]);
      _cachePageBytes(pageIndex, extracted);
      bytes = extracted;
    });
    _extractQueue = current.catchError((Object _) {});
    await current;
    return bytes;
  }

  void _onZoomChanged() {
    final scale = _zoomController.value.getMaxScaleOnAxis();
    final zoomed = scale > 1.01;
    if (zoomed != _isZoomed) {
      setState(() => _isZoomed = zoomed);
    }
  }

  Future<void> _persistProgress(int page) async {
    final numericId = int.tryParse(widget.comicId);
    if (numericId == null || _effectivePageCount <= 0) {
      return;
    }
    try {
      await ref.read(appDatabaseProvider).updateReadingProgress(
            comicId: numericId,
            currentPage: page,
            pageCount: _effectivePageCount,
          );
    } on Object {
      // Ignore persistence errors inside isolated preview/tests.
    }
  }

  @override
  void dispose() {
    if (_activeReaderNotifier != null &&
        _activeReaderNotifier!.state == _activeReaderComicId) {
      _activeReaderNotifier!.state = null;
    }
    _zoomController.removeListener(_onZoomChanged);
    _zoomController.dispose();
    _pageController.dispose();
    _archive?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final dualPage = shouldUseDualPage(
      width: size.width,
      height: size.height,
      userEnabled: _dualPageEnabled,
    );
    final spreads =
        buildReaderSpreads(_effectivePageCount, dualPage: dualPage);

    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _showOverlay = !_showOverlay),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (_statusMessage != null)
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(
                      color: PanelPopTheme.tangerinePop,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      _statusMessage!,
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ],
                ),
              )
            else if (_loadError != null)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'Unable to open comic:\n$_loadError',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70),
                  ),
                ),
              )
            else if (spreads.isEmpty)
              const Center(
                child: Text(
                  'No readable pages found.',
                  style: TextStyle(color: Colors.white70),
                ),
              )
            else
              InteractiveViewer(
                transformationController: _zoomController,
                minScale: 1.0,
                maxScale: 4.0,
                panEnabled: _isZoomed,
                child: PageView.builder(
                  controller: _pageController,
                  reverse: _isRtl,
                  physics: _isZoomed
                      ? const NeverScrollableScrollPhysics()
                      : const PageScrollPhysics(),
                  itemCount: spreads.length,
                  onPageChanged: (spreadIndex) {
                    final newPage = spreads[spreadIndex].first;
                    setState(() => _currentPage = newPage);
                    _persistProgress(newPage);
                    _prefetchAdjacentPages(spreads[spreadIndex].last);
                  },
                  itemBuilder: (context, index) {
                    final pages = spreads[index];
                    final ordered = _isRtl && pages.length == 2
                        ? pages.reversed.toList()
                        : pages;
                    return Row(
                      children: [
                        for (final pageIndex in ordered)
                          Expanded(
                            child: _archive == null
                                ? _ComicPagePlaceholder(
                                    comicId: widget.comicId,
                                    pageNumber: pageIndex + 1,
                                    pageCount: _effectivePageCount,
                                  )
                                : FutureBuilder<Uint8List?>(
                                    future: _loadPageBytes(pageIndex),
                                    builder: (context, snapshot) {
                                      final data = snapshot.data;
                                      if (data != null) {
                                        return Image.memory(
                                          data,
                                          fit: BoxFit.contain,
                                        );
                                      }
                                      if (snapshot.hasError) {
                                        return _ComicPagePlaceholder(
                                          comicId: widget.comicId,
                                          pageNumber: pageIndex + 1,
                                          pageCount: _effectivePageCount,
                                        );
                                      }
                                      return const Center(
                                        child: CircularProgressIndicator(),
                                      );
                                    },
                                  ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            if (_showOverlay)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: Container(
                  color: Colors.black.withValues(alpha: 0.72),
                  child: SafeArea(
                    bottom: false,
                    child: Row(
                      children: [
                        BackButton(
                          color: Colors.white,
                          onPressed: () => context.canPop()
                              ? context.pop()
                              : context.go('/home'),
                        ),
                        Expanded(
                          child: Text(
                            _effectivePageCount == 0
                                ? 'Reader'
                                : 'Page ${_currentPage + 1} / $_effectivePageCount',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () => setState(() => _isRtl = !_isRtl),
                          child: Text(
                            _isRtl ? 'RTL' : 'LTR',
                            style: const TextStyle(
                              color: PanelPopTheme.tangerinePop,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Toggle dual-page spread',
                          icon: Icon(
                            _dualPageEnabled
                                ? Icons.menu_book
                                : Icons.crop_portrait,
                            color: Colors.white,
                          ),
                          onPressed: () => setState(
                            () => _dualPageEnabled = !_dualPageEnabled,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ComicPagePlaceholder extends StatelessWidget {
  const _ComicPagePlaceholder({
    required this.comicId,
    required this.pageNumber,
    required this.pageCount,
  });

  final String comicId;
  final int pageNumber;
  final int pageCount;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: const Color(0xFF171A23),
        border: Border.all(color: Colors.white24, width: 1.5),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Center(
        child: Text(
          'Comic #$comicId\nPage $pageNumber of $pageCount',
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
