import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:skaldfold/core/theme/panel_pop_theme.dart';
import 'package:skaldfold/features/reader/reader_layout.dart';

/// Full comic reader supporting LTR/RTL paging, optional iPad landscape
/// dual-page spreads, pinch-to-zoom (locking swipe while zoomed), and
/// single-tap overlay toggle for the back button.
class ReaderScreen extends StatefulWidget {
  const ReaderScreen({
    super.key,
    required this.comicId,
    this.pageCount = 12,
    this.initialPage = 0,
    this.initialRtl = false,
  });

  final String comicId;
  final int pageCount;
  final int initialPage;
  final bool initialRtl;

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  final TransformationController _zoomController = TransformationController();
  late PageController _pageController;
  late bool _isRtl;
  bool _dualPageEnabled = true;
  bool _showOverlay = true;
  bool _isZoomed = false;
  late int _currentPage;

  @override
  void initState() {
    super.initState();
    _isRtl = widget.initialRtl;
    _currentPage = widget.initialPage.clamp(0, widget.pageCount > 0 ? widget.pageCount - 1 : 0);
    _pageController = PageController(initialPage: _currentPage);
    _zoomController.addListener(_onZoomChanged);
  }

  void _onZoomChanged() {
    final scale = _zoomController.value.getMaxScaleOnAxis();
    final zoomed = scale > 1.01;
    if (zoomed != _isZoomed) {
      setState(() => _isZoomed = zoomed);
    }
  }

  @override
  void dispose() {
    _zoomController.removeListener(_onZoomChanged);
    _zoomController.dispose();
    _pageController.dispose();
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
    final spreads = buildReaderSpreads(widget.pageCount, dualPage: dualPage);

    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _showOverlay = !_showOverlay),
        child: Stack(
          fit: StackFit.expand,
          children: [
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
                  setState(() => _currentPage = spreads[spreadIndex].first);
                },
                itemBuilder: (context, index) {
                  final pages = spreads[index];
                  final ordered =
                      _isRtl && pages.length == 2 ? pages.reversed.toList() : pages;
                  return Row(
                    children: [
                      for (final pageIndex in ordered)
                        Expanded(
                          child: _ComicPagePlaceholder(
                            comicId: widget.comicId,
                            pageNumber: pageIndex + 1,
                            pageCount: widget.pageCount,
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
                            'Page ${_currentPage + 1} / ${widget.pageCount}',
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
                              color: PanelPopTheme.runeAmber,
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
