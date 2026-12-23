import 'package:skaldfold/core/theme/panel_pop_theme.dart';

/// Determines whether the reader should render dual-page spreads.
bool shouldUseDualPage({
  required double width,
  required double height,
  required bool userEnabled,
}) {
  return userEnabled &&
      width >= PanelPopTheme.tabletBreakpoint &&
      width > height;
}

/// Groups zero-based page indices into single-page or dual-page spreads.
List<List<int>> buildReaderSpreads(
  int pageCount, {
  required bool dualPage,
}) {
  if (pageCount <= 0) {
    return const [];
  }
  if (!dualPage) {
    return [for (var i = 0; i < pageCount; i++) [i]];
  }
  final spreads = <List<int>>[];
  for (var i = 0; i < pageCount; i += 2) {
    if (i + 1 < pageCount) {
      spreads.add([i, i + 1]);
    } else {
      spreads.add([i]);
    }
  }
  return spreads;
}

/// Finds the spread index containing [pageIndex], clamped safely to bounds.
int spreadIndexForPage(int pageIndex, List<List<int>> spreads) {
  if (spreads.isEmpty) {
    return 0;
  }
  for (var i = 0; i < spreads.length; i++) {
    if (spreads[i].contains(pageIndex)) {
      return i;
    }
  }
  return pageIndex < 0 ? 0 : spreads.length - 1;
}
