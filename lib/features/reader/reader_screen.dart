import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Placeholder reader screen replaced with full LTR/RTL, dual-page spread,
/// and pinch-zoom engine in Issue #5.
class ReaderScreen extends StatefulWidget {
  const ReaderScreen({super.key, required this.comicId});

  final String comicId;

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  bool _showOverlay = true;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onTap: () => setState(() => _showOverlay = !_showOverlay),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: Text(
                'Comic #${widget.comicId} — Tap to toggle controls',
                style: const TextStyle(color: Colors.white70),
              ),
            ),
            if (_showOverlay)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: BackButton(
                      color: Colors.white,
                      onPressed: () =>
                          context.canPop() ? context.pop() : context.go('/home'),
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
