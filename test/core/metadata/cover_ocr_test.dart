import 'package:flutter_test/flutter_test.dart';
import 'package:skaldfold/core/metadata/cover_ocr.dart';

void main() {
  group('extractAuthorFromOcrLines', () {
    test('extracts author from explicit Written By credit line', () {
      const lines = [
        OcrTextLine(text: 'MARVEL', top: 10, bottom: 40),
        OcrTextLine(text: 'SECRET WARS', top: 80, bottom: 200),
        OcrTextLine(
          text: 'WRITTEN BY JONATHAN HICKMAN',
          top: 850,
          bottom: 890,
        ),
      ];
      expect(
        extractAuthorFromOcrLines(lines, comicTitle: 'Secret Wars (2016)'),
        'Jonathan Hickman',
      );
    });

    test('extracts writer from multi-creator ALL-CAPS credit bar', () {
      const lines = [
        OcrTextLine(text: 'MARVEL COMICS', top: 10, bottom: 50),
        OcrTextLine(text: 'JONATHAN HICKMAN • ESAD RIBIC', top: 100, bottom: 135),
        OcrTextLine(text: 'SECRET WARS', top: 200, bottom: 400),
        OcrTextLine(text: '#1 RATED T', top: 900, bottom: 960),
      ];
      expect(
        extractAuthorFromOcrLines(lines, comicTitle: 'Secret Wars'),
        'Jonathan Hickman',
      );
    });

    test('ignores publisher, rating, price, and title words', () {
      const lines = [
        OcrTextLine(text: 'MARVEL COMICS', top: 10, bottom: 50),
        OcrTextLine(text: 'SECRET WARS', top: 200, bottom: 380),
        OcrTextLine(text: 'RATED T \$3.99', top: 920, bottom: 960),
        OcrTextLine(text: 'DIRECT EDITION', top: 960, bottom: 1000),
      ];
      expect(
        extractAuthorFromOcrLines(lines, comicTitle: 'Secret Wars'),
        isNull,
      );
    });

    test('handles single-surname creator bars like HICKMAN • RIBIC', () {
      const lines = [
        OcrTextLine(text: 'HICKMAN • RIBIC', top: 60, bottom: 95),
        OcrTextLine(text: 'SECRET WARS', top: 200, bottom: 400),
        OcrTextLine(text: 'ISSUE 1', top: 900, bottom: 940),
      ];
      expect(
        extractAuthorFromOcrLines(lines, comicTitle: 'Secret Wars'),
        'Hickman',
      );
    });

    test('handles Story & Art By explicit credit with multiple creators', () {
      const lines = [
        OcrTextLine(
          text: 'Story & Art by Frank Miller & Lynn Varley',
          top: 820,
          bottom: 860,
        ),
      ];
      expect(
        extractAuthorFromOcrLines(lines, comicTitle: '300'),
        'Frank Miller',
      );
    });
  });
}
