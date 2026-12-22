import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:skaldfold/core/theme/panel_pop_theme.dart';

/// Circular outlined back button matching the Stitch mobile & tablet headers.
class StitchBackButton extends StatelessWidget {
  const StitchBackButton({super.key, this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return IconButton(
      onPressed: onPressed ??
          () => context.canPop() ? context.pop() : context.go('/home'),
      icon: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: isDark
              ? PanelPopTheme.darkSurface
              : PanelPopTheme.lightSurfaceLowest,
          border: Border.all(
            color:
                isDark ? PanelPopTheme.darkBorder : PanelPopTheme.lightBorder,
            width: 1.4,
          ),
        ),
        child: const Icon(Icons.arrow_back, size: 18),
      ),
    );
  }
}

/// Compact pill badge used for `ISSUE #01`, `63% READ`, `4 ISSUES`, etc.
class StitchBadgePill extends StatelessWidget {
  const StitchBadgePill({
    super.key,
    required this.label,
    this.highlighted = false,
  });

  final String label;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = highlighted
        ? PanelPopTheme.tangerineDark
        : (isDark ? PanelPopTheme.darkSurface : PanelPopTheme.lightSurfaceLow);
    final fg = highlighted
        ? const Color(0xFF141B2D)
        : (isDark ? PanelPopTheme.darkText : PanelPopTheme.lightText);
    final border = highlighted
        ? PanelPopTheme.tangerinePop
        : (isDark ? PanelPopTheme.darkBorder : PanelPopTheme.lightBorder);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border, width: 1.25),
      ),
      child: Text(
        label,
        style: PanelPopTheme.mono(11, color: fg, weight: FontWeight.w700),
      ),
    );
  }
}

/// Primary pill CTA button matching Stitch (`Sign In`, `Continue Reading`, etc.).
class StitchPrimaryButton extends StatelessWidget {
  const StitchPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: double.infinity,
      height: 50,
      child: ElevatedButton(
        onPressed: busy ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          elevation: 0,
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        child: busy
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 19),
                    const SizedBox(width: 8),
                  ],
                  Text(label),
                ],
              ),
      ),
    );
  }
}

/// Secondary outlined pill button matching Stitch.
class StitchOutlinedButton extends StatelessWidget {
  const StitchOutlinedButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          backgroundColor: isDark
              ? PanelPopTheme.darkSurface
              : PanelPopTheme.lightSurfaceLowest,
          foregroundColor:
              isDark ? PanelPopTheme.darkText : PanelPopTheme.lightText,
          side: BorderSide(
            color:
                isDark ? PanelPopTheme.darkBorder : PanelPopTheme.lightBorder,
            width: 1.4,
          ),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18),
              const SizedBox(width: 8),
            ],
            Text(label),
          ],
        ),
      ),
    );
  }
}

/// Persistent pill-highlighted bottom navigation bar (`Home`, `Queue`, `Settings`).
class StitchBottomNav extends StatelessWidget {
  const StitchBottomNav({super.key, required this.currentIndex});

  final int currentIndex;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg =
        isDark ? PanelPopTheme.darkSurfaceLow : PanelPopTheme.lightSurfaceLowest;
    final border =
        isDark ? PanelPopTheme.darkBorder : PanelPopTheme.lightBorder;

    return Container(
      decoration: BoxDecoration(
        color: bg,
        border: Border(top: BorderSide(color: border, width: 1.2)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              _NavItem(
                icon: Icons.home_outlined,
                selectedIcon: Icons.home,
                label: 'Home',
                selected: currentIndex == 0,
                onTap: () => context.go('/home'),
              ),
              _NavItem(
                icon: Icons.bookmarks_outlined,
                selectedIcon: Icons.bookmarks,
                label: 'Lists',
                selected: currentIndex == 3,
                onTap: () => context.push('/downloads'),
              ),
              _NavItem(
                icon: Icons.queue_play_next_outlined,
                selectedIcon: Icons.queue_play_next,
                label: 'Queue',
                selected: currentIndex == 1,
                onTap: () => context.push('/queue'),
              ),
              _NavItem(
                icon: Icons.settings_outlined,
                selectedIcon: Icons.settings,
                label: 'Settings',
                selected: currentIndex == 2,
                onTap: () => context.push('/settings'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = selected ? scheme.onPrimary : scheme.onSurface.withValues(alpha: 0.78);

    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: selected
              ? BoxDecoration(
                  color: scheme.primary,
                  borderRadius: BorderRadius.circular(999),
                )
              : null,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(selected ? selectedIcon : icon, color: fg, size: 20),
              const SizedBox(height: 2),
              Text(
                label,
                style: TextStyle(
                  color: fg,
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
