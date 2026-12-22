import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:skaldfold/core/metadata/filename_parser.dart';

/// Metadata resolved externally for a comic edition.
class ResolvedComicMetadata {
  const ResolvedComicMetadata({
    required this.title,
    this.author,
    this.publishedYear,
    this.coverUrl,
  });

  final String title;
  final String? author;
  final int? publishedYear;
  final String? coverUrl;
}

/// Abstract lookup provider for scan-time comic author/metadata enrichment.
abstract class ComicMetadataLookup {
  Future<ResolvedComicMetadata?> lookup(ParsedComicFilename parsed);
}

final RegExp _kYearInDate = RegExp(r'\b(19\d{2}|20\d{2})\b');

/// Scores a candidate match against [parsed], heavily prioritizing exact
/// release year matches so different editions (e.g. Secret Wars 1984 vs 2015)
/// resolve to their corresponding authors.
int scoreMetadataCandidate({
  required ParsedComicFilename parsed,
  required String candidateTitle,
  required int? candidateYear,
  required bool hasAuthor,
}) {
  var score = 0;
  final target = parsed.title.toLowerCase();
  final cand = candidateTitle.toLowerCase();

  if (cand == target) {
    score += 50;
  } else if (cand.contains(target) || target.contains(cand)) {
    score += 25;
  }

  if (hasAuthor) {
    score += 10;
  }

  if (parsed.year != null && candidateYear != null) {
    final diff = (parsed.year! - candidateYear).abs();
    if (diff == 0) {
      score += 60;
    } else if (diff == 1) {
      // Collected digital editions often carry publication year +1 (e.g. 2015 -> 2016).
      score += 35;
    } else if (diff <= 3) {
      score += 10;
    } else {
      score -= 25;
    }
  }

  return score;
}

/// Zero-cost (\$0/mo) metadata lookup using the public Google Books Volumes API
/// (no API key required). Matches by clean title + year.
class GoogleBooksComicMetadataLookup implements ComicMetadataLookup {
  GoogleBooksComicMetadataLookup({http.Client? httpClient})
      : _client = httpClient ?? http.Client();

  final http.Client _client;

  @override
  Future<ResolvedComicMetadata?> lookup(ParsedComicFilename parsed) async {
    final query = parsed.year != null
        ? 'intitle:${parsed.title} ${parsed.year}'
        : 'intitle:${parsed.title}';
    final uri = Uri.https('www.googleapis.com', '/books/v1/volumes', {
      'q': query,
      'maxResults': '10',
      'printType': 'books',
    });

    http.Response response;
    try {
      response = await _client.get(uri);
    } on Object {
      return null;
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return null;
    }

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final items = decoded['items'] as List<dynamic>?;
    if (items == null || items.isEmpty) {
      return null;
    }

    ResolvedComicMetadata? best;
    var bestScore = -999;

    for (final raw in items) {
      final map = raw as Map<String, dynamic>;
      final info = map['volumeInfo'] as Map<String, dynamic>?;
      if (info == null) {
        continue;
      }
      final title = (info['title'] as String?)?.trim();
      if (title == null || title.isEmpty) {
        continue;
      }
      final authors = (info['authors'] as List<dynamic>?)
          ?.whereType<String>()
          .where((a) => a.trim().isNotEmpty)
          .toList();
      final authorStr =
          (authors == null || authors.isEmpty) ? null : authors.join(', ');

      final publishedDate = info['publishedDate'] as String?;
      int? pubYear;
      if (publishedDate != null) {
        final match = _kYearInDate.firstMatch(publishedDate);
        if (match != null) {
          pubYear = int.tryParse(match.group(1)!);
        }
      }

      final imageLinks = info['imageLinks'] as Map<String, dynamic>?;
      final thumb = (imageLinks?['thumbnail'] as String?)
          ?.replaceFirst('http://', 'https://');

      final score = scoreMetadataCandidate(
        parsed: parsed,
        candidateTitle: title,
        candidateYear: pubYear,
        hasAuthor: authorStr != null,
      );

      if (score > bestScore) {
        bestScore = score;
        best = ResolvedComicMetadata(
          title: title,
          author: authorStr,
          publishedYear: pubYear,
          coverUrl: thumb,
        );
      }
    }

    return bestScore >= 25 ? best : null;
  }
}

/// Zero-cost (\$0/mo) metadata lookup using the public Open Library Search API
/// (no API key required, reliable rate limits, exact covers via `cover_i`).
class OpenLibraryComicMetadataLookup implements ComicMetadataLookup {
  OpenLibraryComicMetadataLookup({http.Client? httpClient})
      : _client = httpClient ?? http.Client();

  final http.Client _client;

  static const Map<String, String> _headers = {
    'User-Agent':
        'SkaldfoldComicReader/0.3 (https://github.com/oneiric-matrix/Skaldfold)',
  };

  @override
  Future<ResolvedComicMetadata?> lookup(ParsedComicFilename parsed) async {
    final queries = <Map<String, String>>[
      {
        'title': parsed.title,
        'q': parsed.year != null ? 'comics ${parsed.year}' : 'comics',
        'limit': '8',
        'fields': 'title,author_name,first_publish_year,publish_year,cover_i',
      },
      if (parsed.year != null)
        {
          'title': parsed.title,
          'q': '${parsed.year}',
          'limit': '8',
          'fields': 'title,author_name,first_publish_year,publish_year,cover_i',
        },
    ];

    for (final params in queries) {
      final match = await _queryOnce(parsed, params);
      if (match != null) {
        return match;
      }
    }
    return null;
  }

  Future<ResolvedComicMetadata?> _queryOnce(
    ParsedComicFilename parsed,
    Map<String, String> params,
  ) async {
    final uri = Uri.https('openlibrary.org', '/search.json', params);
    http.Response response;
    try {
      response = await _client
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 6));
    } on Object {
      return null;
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return null;
    }

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final docs = decoded['docs'] as List<dynamic>?;
    if (docs == null || docs.isEmpty) {
      return null;
    }

    ResolvedComicMetadata? best;
    var bestScore = -999;

    for (final raw in docs) {
      final map = raw as Map<String, dynamic>;
      final title = (map['title'] as String?)?.trim();
      if (title == null || title.isEmpty) {
        continue;
      }
      final authors = (map['author_name'] as List<dynamic>?)
          ?.whereType<String>()
          .where((a) => a.trim().isNotEmpty)
          .toList();
      final authorStr =
          (authors == null || authors.isEmpty) ? null : authors.join(', ');

      final years = (map['publish_year'] as List<dynamic>?)
              ?.whereType<int>()
              .toList() ??
          const <int>[];
      int? candidateYear = map['first_publish_year'] as int?;
      if (parsed.year != null && years.contains(parsed.year)) {
        candidateYear = parsed.year;
      } else if (candidateYear == null && years.isNotEmpty) {
        candidateYear = years.first;
      }

      final coverId = map['cover_i'];
      final coverUrl = coverId == null
          ? null
          : 'https://covers.openlibrary.org/b/id/$coverId-L.jpg';

      final score = scoreMetadataCandidate(
        parsed: parsed,
        candidateTitle: title,
        candidateYear: candidateYear,
        hasAuthor: authorStr != null,
      );

      if (score > bestScore) {
        bestScore = score;
        best = ResolvedComicMetadata(
          title: title,
          author: authorStr,
          publishedYear: candidateYear,
          coverUrl: coverUrl,
        );
      }
    }

    return bestScore >= 40 ? best : null;
  }
}
