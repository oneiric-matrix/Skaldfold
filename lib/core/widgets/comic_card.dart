import 'package:flutter/material.dart';
import 'package:skaldfold/core/theme/panel_pop_theme.dart';
import 'package:skaldfold/core/widgets/skaldfold_logo.dart';

/// Displays a comic cover with optional bottom progress bar and missing-file
/// greyed-out state (which disables both tap and long-press interactions).
class ComicCard extends StatelessWidget {
  const ComicCard({
    super.key,
    required this.title,
    this.progress = 0.0,
    this.isMissing = false,
    this.coverWidget,
    this.onTap,
    this.onLongPress,
  });

  final String title;
  final double progress;
  final bool isMissing;
  final Widget? coverWidget;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final clampedProgress = progress.clamp(0.0, 1.0);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final borderColor =
        isDark ? const Color(0xFF2E3546) : PanelPopTheme.lightInk;

    Widget cardBody = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: isDark ? PanelPopTheme.darkCard : const Color(0xFFE7DFCF),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: borderColor, width: 2),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              fit: StackFit.expand,
              children: [
                coverWidget ??
                    const Center(
                      child: SkaldfoldLogo(size: 40, showWordmark: false),
                    ),
                if (clampedProgress > 0)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: LinearProgressIndicator(
                      value: clampedProgress,
                      minHeight: 5,
                      backgroundColor: Colors.black54,
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        PanelPopTheme.runeAmber,
                      ),
                    ),
                  ),
                if (isMissing)
                  Positioned(
                    top: 6,
                    right: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black87,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Text(
                        'MISSING',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: isMissing
                ? Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.45)
                : Theme.of(context).colorScheme.onSurface,
          ),
        ),
      ],
    );

    if (isMissing) {
      cardBody = ColorFiltered(
        colorFilter: const ColorFilter.matrix(<double>[
          0.2126, 0.7152, 0.0722, 0, 0,
          0.2126, 0.7152, 0.0722, 0, 0,
          0.2126, 0.7152, 0.0722, 0, 0,
          0, 0, 0, 1, 0,
        ]),
        child: Opacity(opacity: 0.55, child: cardBody),
      );
      return IgnorePointer(child: cardBody);
    }

    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: cardBody,
    );
  }
}
