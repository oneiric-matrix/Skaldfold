import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:skaldfold/core/metadata/filename_parser.dart';
import 'package:skaldfold/core/metadata/metadata_lookup.dart';

void main() {
  group('parseComicFilename', () {
    test('cleans scan-group tags and extracts release year', () {
      final parsed = parseComicFilename(
        'Secret Wars (2016) (digital) (Minutemen-Slayer).cbr',
      );
      expect(parsed.title, 'Secret Wars');
      expect(parsed.year, 2016);
      expect(parsed.issueNumber, isNull);
    });

    test('extracts issue/volume numbers and older years', () {
      final p1 = parseComicFilename('Secret Wars (1984) #01.cbz');
      expect(p1.title, 'Secret Wars');
      expect(p1.year, 1984);
      expect(p1.issueNumber, '01');

      final p2 = parseComicFilename('Saga_Vol._3_(2014)_[HD].cbr');
      expect(p2.title, 'Saga');
      expect(p2.year, 2014);
      expect(p2.issueNumber, '3');
    });
  });

  group('GoogleBooksComicMetadataLookup', () {
    test('selects matching author by edition year (1984 vs 2016)', () async {
      final mock = MockClient((_) async {
        return http.Response(
          jsonEncode({
            'items': [
              {
                'volumeInfo': {
                  'title': 'Secret Wars',
                  'authors': ['Jim Shooter'],
                  'publishedDate': '1984-05-01',
                  'imageLinks': {
                    'thumbnail': 'http://example.com/1984.jpg',
                  },
                },
              },
              {
                'volumeInfo': {
                  'title': 'Secret Wars',
                  'authors': ['Jonathan Hickman'],
                  'publishedDate': '2016-03-01',
                  'imageLinks': {
                    'thumbnail': 'http://example.com/2016.jpg',
                  },
                },
              },
            ],
          }),
          200,
        );
      });

      final lookup = GoogleBooksComicMetadataLookup(httpClient: mock);

      final res2016 = await lookup.lookup(
        const ParsedComicFilename(title: 'Secret Wars', year: 2016),
      );
      expect(res2016?.author, 'Jonathan Hickman');
      expect(res2016?.publishedYear, 2016);
      expect(res2016?.coverUrl, 'https://example.com/2016.jpg');

      final res1984 = await lookup.lookup(
        const ParsedComicFilename(title: 'Secret Wars', year: 1984),
      );
      expect(res1984?.author, 'Jim Shooter');
      expect(res1984?.publishedYear, 1984);
      expect(res1984?.coverUrl, 'https://example.com/1984.jpg');
    });

    test('returns null cleanly on non-200 HTTP response or empty items',
        () async {
      final errClient = MockClient((_) async => http.Response('fail', 500));
      expect(
        await GoogleBooksComicMetadataLookup(httpClient: errClient).lookup(
          const ParsedComicFilename(title: 'Secret Wars'),
        ),
        isNull,
      );

      final emptyClient = MockClient((_) async => http.Response('{}', 200));
      expect(
        await GoogleBooksComicMetadataLookup(httpClient: emptyClient).lookup(
          const ParsedComicFilename(title: 'Secret Wars'),
        ),
        isNull,
      );
    });
  });

  group('OpenLibraryComicMetadataLookup', () {
    test('matches Secret Wars (2016) to Jonathan Hickman with cover_i URL',
        () async {
      final mock = MockClient((_) async {
        return http.Response(
          jsonEncode({
            'docs': [
              {
                'title': 'Star Wars: Darth Vader Vol. 2: Shadows and Secrets',
                'author_name': ['Kieron Gillen'],
                'publish_year': [2016],
                'cover_i': 8460085,
              },
              {
                'title': 'Secret Wars',
                'author_name': ['Jonathan Hickman'],
                'publish_year': [2016],
                'cover_i': 8460133,
              },
            ],
          }),
          200,
        );
      });

      final result = await OpenLibraryComicMetadataLookup(httpClient: mock)
          .lookup(const ParsedComicFilename(title: 'Secret Wars', year: 2016));
      expect(result?.author, 'Jonathan Hickman');
      expect(result?.publishedYear, 2016);
      expect(
        result?.coverUrl,
        'https://covers.openlibrary.org/b/id/8460133-L.jpg',
      );
    });
  });
}
