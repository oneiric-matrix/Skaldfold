import 'package:path/path.dart' as p;

/// Supported comic page image extensions (lowercase, with leading dot).
const Set<String> kSupportedImageExtensions = {
  '.jpg',
  '.jpeg',
  '.png',
  '.webp',
  '.gif',
  '.bmp',
};

/// Case-insensitive basename keywords used as fallback cover candidates.
const List<String> _kCoverKeywords = ['cover', 'front', 'poster', '000'];

final RegExp _kChunkPattern = RegExp(r'(\d+|\D+)');

/// Compares two strings using natural ordering (`page2.jpg` before `page10.jpg`).
int naturalCompare(String a, String b) {
  final aMatches = _kChunkPattern.allMatches(a.toLowerCase()).toList();
  final bMatches = _kChunkPattern.allMatches(b.toLowerCase()).toList();
  final minLen =
      aMatches.length < bMatches.length ? aMatches.length : bMatches.length;

  for (var i = 0; i < minLen; i++) {
    final aPart = aMatches[i].group(0)!;
    final bPart = bMatches[i].group(0)!;
    final aNum = int.tryParse(aPart);
    final bNum = int.tryParse(bPart);

    int cmp;
    if (aNum != null && bNum != null) {
      cmp = aNum.compareTo(bNum);
      if (cmp == 0) {
        cmp = aPart.length.compareTo(bPart.length);
      }
    } else {
      cmp = aPart.compareTo(bPart);
    }

    if (cmp != 0) {
      return cmp;
    }
  }
  return aMatches.length.compareTo(bMatches.length);
}

/// Filters archive entries to readable comic page images (ignoring `__MACOSX/`
/// and hidden dotfiles) and returns them in natural sort order.
List<String> sortedImageEntries(Iterable<String> entryNames) {
  final images = <String>[];
  for (final raw in entryNames) {
    final normalized = raw.replaceAll('\\', '/');
    if (normalized.isEmpty || normalized.endsWith('/')) {
      continue;
    }
    if (normalized.startsWith('__MACOSX/') ||
        normalized.contains('/__MACOSX/')) {
      continue;
    }
    final baseName = p.posix.basename(normalized);
    if (baseName.startsWith('.')) {
      continue;
    }
    final ext = p.posix.extension(baseName).toLowerCase();
    if (kSupportedImageExtensions.contains(ext)) {
      images.add(raw);
    }
  }
  images.sort(naturalCompare);
  return images;
}

/// Selects the cover/poster entry name from an archive using Skaldfold's
/// 4-tier priority strategy:
/// 1. `ComicInfo.xml` `FrontCover` index (if valid and in bounds).
/// 2. Filename keyword match (`cover`, `front`, `poster`, `000`).
/// 3. Natural-sorted first image entry.
/// 4. `null` (caller renders the Nordic rune placeholder).
String? selectCoverEntry(
  Iterable<String> entryNames, {
  int? frontCoverIndex,
}) {
  final images = sortedImageEntries(entryNames);
  if (images.isEmpty) {
    return null;
  }

  // 1. ComicInfo.xml FrontCover hint.
  if (frontCoverIndex != null &&
      frontCoverIndex >= 0 &&
      frontCoverIndex < images.length) {
    return images[frontCoverIndex];
  }

  // 2. Filename keyword match.
  for (final entry in images) {
    final baseName = p.posix.basename(entry.replaceAll('\\', '/')).toLowerCase();
    for (final keyword in _kCoverKeywords) {
      if (baseName.contains(keyword)) {
        return entry;
      }
    }
  }

  // 3. Natural-sorted first image.
  return images.first;
}
