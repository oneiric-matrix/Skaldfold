import 'package:flutter_test/flutter_test.dart';
import 'package:skaldfold/core/metadata/comic_info_parser.dart';

void main() {
  group('ComicInfo.tryParse', () {
    test('returns null for empty or whitespace-only input', () {
      expect(ComicInfo.tryParse(''), isNull);
      expect(ComicInfo.tryParse('   \n\t  '), isNull);
    });

    test('returns null for malformed XML', () {
      expect(ComicInfo.tryParse('<ComicInfo><Title>Broken'), isNull);
      expect(ComicInfo.tryParse('not xml at all'), isNull);
    });

    test('parses all supported fields including FrontCover page index', () {
      const xml = '''
        <ComicInfo>
          <Title>The Rune Keepers</Title>
          <Series>Skaldfold Tales</Series>
          <Number>1</Number>
          <Writer>Eirik Skald</Writer>
          <Penciller>Freya Art</Penciller>
          <PageCount>28</PageCount>
          <Pages>
            <Page Image="0" Type="InnerCover" />
            <Page Image="2" Type="FrontCover" />
          </Pages>
        </ComicInfo>
      ''';

      final info = ComicInfo.tryParse(xml);
      expect(info, isNotNull);
      expect(info!.title, 'The Rune Keepers');
      expect(info.series, 'Skaldfold Tales');
      expect(info.number, '1');
      expect(info.author, 'Eirik Skald');
      expect(info.pageCount, 28);
      expect(info.frontCoverIndex, 2);
    });

    test('falls back through Penciller, Inker, and Colorist for author', () {
      expect(
        ComicInfo.tryParse('<ComicInfo><Penciller>P1</Penciller></ComicInfo>')
            ?.author,
        'P1',
      );
      expect(
        ComicInfo.tryParse('<ComicInfo><Inker>I1</Inker></ComicInfo>')?.author,
        'I1',
      );
      expect(
        ComicInfo.tryParse('<ComicInfo><Colorist>C1</Colorist></ComicInfo>')
            ?.author,
        'C1',
      );
    });

    test('handles blank tags, invalid PageCount, and missing/invalid FrontCover',
        () {
      const xml = '''
        <ComicInfo>
          <Title>   </Title>
          <PageCount>abc</PageCount>
          <Pages>
            <Page Image="-1" Type="FrontCover" />
            <Page Image="bad" Type="FrontCover" />
            <Page Type="FrontCover" />
            <Page Image="0" Type="Story" />
          </Pages>
        </ComicInfo>
      ''';

      final info = ComicInfo.tryParse(xml);
      expect(info, isNotNull);
      expect(info!.title, isNull);
      expect(info.author, isNull);
      expect(info.pageCount, isNull);
      expect(info.frontCoverIndex, isNull);
    });

    test('returns null frontCoverIndex when Pages element is absent', () {
      final info = ComicInfo.tryParse('<ComicInfo><Title>Only</Title></ComicInfo>');
      expect(info, isNotNull);
      expect(info!.frontCoverIndex, isNull);
    });
  });
}
