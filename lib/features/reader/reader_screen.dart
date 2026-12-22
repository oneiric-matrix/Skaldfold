import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:skaldfold/core/archive/comic_archive.dart';
import 'package:skaldfold/core/state/library_providers.dart';
import 'package:skaldfold/core/theme/panel_pop_theme.dart';
import 'package:skaldfold/data/db/app_database.dart';
import 'package:skaldfold/features/reader/reader_layout.dart';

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
  final Map<int, Uint8List> _pageCache = {};
  late int _effectivePageCount;
  String? _loadError;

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
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadComicArchive());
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
      if (source == null || source.kind != SourceKind.local) {
        if (mounted) {
          setState(() {
            _effectivePageCount = comic.pageCount;
            _currentPage = comic.currentPage;
          });
        }
        return;
      }
      final fullPath = p.join(source.uriOrId, comic.relativePathOrId);
      final archive = await openComicArchive(fullPath);
      final entries = await archive.sortedPageEntries();
      if (!mounted) {
        await archive.close();
        return;
      }
      setState(() {
        _archive = archive;
        _pageEntries = entries;
        _effectivePageCount =
            entries.isNotEmpty ? entries.length : comic.pageCount;
        _currentPage = comic.currentPage.clamp(
          0,
          _effectivePageCount > 0 ? _effectivePageCount - 1 : 0,
        );
      });
    } on Object catch (e) {
      if (mounted) {
        setState(() => _loadError = '$e');
      }
    }
  }

  Future<Uint8List?> _loadPageBytes(int pageIndex) async {
    if (_pageCache.containsKey(pageIndex)) {
      return _pageCache[pageIndex];
    }
    final archive = _archive;
    if (archive == null || pageIndex < 0 || pageIndex >= _pageEntries.length) {
      return null;
    }
    final bytes = await archive.readEntry(_pageEntries[pageIndex]);
    _pageCache[pageIndex] = bytes;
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
            if (_loadError != null)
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
