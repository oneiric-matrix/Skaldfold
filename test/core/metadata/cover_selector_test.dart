import 'package:flutter_test/flutter_test.dart';
import 'package:skaldfold/core/metadata/cover_selector.dart';

void main() {
  group('naturalCompare', () {
    test('orders numeric chunks numerically rather than lexicographically', () {
      expect(naturalCompare('page2.jpg', 'page10.jpg'), lessThan(0));
      expect(naturalCompare('page10.jpg', 'page2.jpg'), greaterThan(0));
      expect(naturalCompare('page01.jpg', 'page1.jpg'), greaterThan(0));
      expect(naturalCompare('a.jpg', 'a.jpg'), 0);
      expect(naturalCompare('a', 'a1'), lessThan(0));
    });
  });

  group('sortedImageEntries', () {
    test('filters out directories, macOS junk, dotfiles, and non-images', () {
      final entries = [
        'folder/',
        '',
        '__MACOSX/page1.jpg',
        'sub/__MACOSX/page2.jpg',
        '.hidden.jpg',
        'sub/.DS_Store',
        'ComicInfo.xml',
        'page10.JPG',
        'page2.png',
        r'sub\page1.webp',
      ];

      final sorted = sortedImageEntries(entries);
      expect(sorted, [
        'page2.png',
        'page10.JPG',
        r'sub\page1.webp',
      ]);
    });
  });

  group('selectCoverEntry', () {
    test('returns null when no valid image entries exist', () {
      expect(selectCoverEntry(['ComicInfo.xml', 'notes.txt']), isNull);
      expect(selectCoverEntry(const []), isNull);
    });

    test('prioritizes ComicInfo.xml frontCoverIndex when in bounds', () {
      final entries = ['000_cover.jpg', 'page1.jpg', 'page2.jpg'];
      expect(selectCoverEntry(entries, frontCoverIndex: 2), 'page2.jpg');
    });

    test('ignores out-of-bounds or negative frontCoverIndex', () {
      final entries = ['page1.jpg', 'poster.jpg'];
      expect(selectCoverEntry(entries, frontCoverIndex: -1), 'poster.jpg');
      expect(selectCoverEntry(entries, frontCoverIndex: 99), 'poster.jpg');
    });

    test('falls back to filename keyword match before first image', () {
      expect(
        selectCoverEntry(['page1.jpg', 'my_Cover.png', 'page2.jpg']),
        'my_Cover.png',
      );
      expect(
        selectCoverEntry(['page1.jpg', 'front.jpg']),
        'front.jpg',
      );
      expect(
        selectCoverEntry(['page1.jpg', '000.jpg']),
        '000.jpg',
      );
    });

    test('falls back to natural-sorted first image when no hint matches', () {
      expect(
        selectCoverEntry(['page10.jpg', 'page2.jpg', 'page1.jpg']),
        'page1.jpg',
      );
    });
  });
}
