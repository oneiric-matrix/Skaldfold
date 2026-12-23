import 'package:flutter/material.dart';
import 'package:skaldfold/core/theme/panel_pop_theme.dart';
import 'package:skaldfold/core/widgets/skaldfold_logo.dart';

/// Displays a comic cover matching the Stitch PanelPop design system:
/// `12px` rounded panel, crisp border, Tangerine bottom progress bar, and
/// greyed-out non-interactive missing state.
class ComicCard extends StatelessWidget {
  const ComicCard({
    super.key,
    required this.title,
    this.progress = 0.0,
    this.isMissing = false,
    this.isSelected = false,
    this.isDownloading = false,
    this.downloadProgress,
    this.isDownloadQueued = false,
    this.isDownloaded = false,
    this.isScanning = false,
    this.scanStage,
    this.coverWidget,
    this.onTap,
    this.onLongPress,
  });

  final String title;
  final double progress;
  final bool isMissing;
  final bool isSelected;
  final bool isDownloading;
  /// Download progress `0.0`–`1.0`, or `null` for an indeterminate bar.
  final double? downloadProgress;
  final bool isDownloadQueued;
  final bool isDownloaded;
  final bool isScanning;
  /// Optional short label describing the active scan stage (e.g. `COVER`, `META`).
  final String? scanStage;
  final Widget? coverWidget;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final clampedProgress = progress.clamp(0.0, 1.0);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final borderColor =
        isDark ? PanelPopTheme.darkBorder : PanelPopTheme.lightBorder;

    Widget cardBody = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: isDark
                  ? PanelPopTheme.darkSurface
                  : PanelPopTheme.lightSurfaceLow,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isSelected ? PanelPopTheme.tangerinePop : borderColor,
                width: isSelected ? 2.5 : 1.5,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              fit: StackFit.expand,
              children: [
                coverWidget ??
                    const Center(
                      child: SkaldfoldLogo(size: 38, showWordmark: false),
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
                        PanelPopTheme.tangerinePop,
                      ),
                    ),
                  ),
                if (isDownloading)
                  Positioned(
                    top: 6,
                    left: 6,
                    right: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: PanelPopTheme.darkSurfaceLowest
                            .withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: PanelPopTheme.tangerinePop,
                          width: 1.2,
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'DOWNLOADING',
                                style: TextStyle(
                                  fontSize: 7,
                                  fontWeight: FontWeight.w800,
                                  color: PanelPopTheme.tangerinePop,
                                ),
                              ),
                              if (downloadProgress != null)
                                Text(
                                  '${(downloadProgress!.clamp(0.0, 1.0) * 100).round()}%',
                                  style: const TextStyle(
                                    fontSize: 7,
                                    fontWeight: FontWeight.w800,
                                    color: PanelPopTheme.tangerinePop,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: downloadProgress?.clamp(0.0, 1.0),
                              minHeight: 4,
                              backgroundColor: Colors.white24,
                              valueColor: const AlwaysStoppedAnimation<Color>(
                                PanelPopTheme.tangerinePop,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else if (isScanning)
                  Positioned(
                    top: 6,
                    left: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: PanelPopTheme.darkSurfaceLowest
                            .withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: PanelPopTheme.tangerinePop,
                          width: 1.2,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(
                            width: 10,
                            height: 10,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.8,
                              color: PanelPopTheme.tangerinePop,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            scanStage ?? 'SCAN',
                            style: const TextStyle(
                              fontSize: 8,
                              fontWeight: FontWeight.w800,
                              color: PanelPopTheme.tangerinePop,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else if (isDownloadQueued)
                  Positioned(
                    top: 6,
                    left: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: PanelPopTheme.darkSurfaceLowest
                            .withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: Colors.white54,
                          width: 1,
                        ),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.schedule,
                            size: 10,
                            color: Colors.white70,
                          ),
                          SizedBox(width: 3),
                          Text(
                            'Q',
                            style: TextStyle(
                              fontSize: 8,
                              fontWeight: FontWeight.w800,
                              color: Colors.white70,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else if (isDownloaded)
                  Positioned(
                    top: 6,
                    left: 6,
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: PanelPopTheme.darkSurfaceLowest
                            .withValues(alpha: 0.85),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: PanelPopTheme.tangerinePop,
                          width: 1,
                        ),
                      ),
                      child: const Icon(
                        Icons.offline_pin,
                        size: 12,
                        color: PanelPopTheme.tangerinePop,
                      ),
                    ),
                  ),
                if (isSelected)
                  Positioned(
                    top: 6,
                    right: 6,
                    child: Container(
                      width: 24,
                      height: 24,
                      decoration: const BoxDecoration(
                        color: PanelPopTheme.tangerinePop,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.check,
                        size: 16,
                        color: Colors.black87,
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
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'MISSING',
                        style: PanelPopTheme.mono(
                          8,
                          color: Colors.white70,
                          weight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (title.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            title,
            maxLines: 1,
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
        child: Opacity(opacity: 0.5, child: cardBody),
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
