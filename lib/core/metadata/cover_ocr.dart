import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// A single recognized line of text returned by on-device cover OCR.
class OcrTextLine {
  const OcrTextLine({
    required this.text,
    this.top = 0,
    this.bottom = 0,
    this.left = 0,
    this.right = 0,
    this.height = 0,
  });

  final String text;
  final double top;
  final double bottom;
  final double left;
  final double right;
  final double height;
}

/// Abstract on-device OCR recognizer for extracting creator credits from covers.
abstract class CoverTextRecognizer {
  Future<List<OcrTextLine>> recognizeText(String imagePath);
}

/// Android ML Kit text recognizer backed by `MethodChannel('com.oneiricmatrix.skaldfold/ocr')`.
/// Returns an empty list on platforms without native OCR wired up.
class PlatformCoverTextRecognizer implements CoverTextRecognizer {
  PlatformCoverTextRecognizer({MethodChannel? channel})
      : _channel = channel ??
            const MethodChannel('com.oneiricmatrix.skaldfold/ocr');

  final MethodChannel _channel;

  @override
  Future<List<OcrTextLine>> recognizeText(String imagePath) async {
    if (kIsWeb || !Platform.isAndroid) {
      return const [];
    }
    try {
      final result = await _channel.invokeMethod<List<Object?>>(
        'recognizeText',
        {'imagePath': imagePath},
      );
      if (result == null || result.isEmpty) {
        return const [];
      }
      final lines = <OcrTextLine>[];
      for (final item in result) {
        if (item is Map) {
          final text = (item['text'] as String?)?.trim() ?? '';
          if (text.isEmpty) {
            continue;
          }
          lines.add(
            OcrTextLine(
              text: text,
              top: (item['top'] as num?)?.toDouble() ?? 0,
              bottom: (item['bottom'] as num?)?.toDouble() ?? 0,
              left: (item['left'] as num?)?.toDouble() ?? 0,
              right: (item['right'] as num?)?.toDouble() ?? 0,
              height: (item['height'] as num?)?.toDouble() ?? 0,
            ),
          );
        }
      }
      return lines;
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }
}

/// Common comic cover noise words that are never author names.
const Set<String> _kCoverStopWords = {
  'marvel',
  'comics',
  'comic',
  'dc',
  'image',
  'vertigo',
  'dark',
  'horse',
  'idw',
  'boom',
  'studios',
  'studio',
  'valiant',
  'dynamite',
  'entertainment',
  'press',
  'books',
  'book',
  'graphic',
  'novel',
  'volume',
  'vol',
  'issue',
  'part',
  'edition',
  'direct',
  'variant',
  'cover',
  'rated',
  'parental',
  'advisory',
  'explicit',
  'content',
  'all',
  'new',
  'now',
  'legacy',
  'rebirth',
  'infinite',
  'deluxe',
  'omnibus',
  'collects',
  'collecting',
  'presents',
  'present',
  'special',
  'annual',
  'giant',
  'size',
  'digital',
  'exclusive',
  'limited',
  'series',
  'chapter',
  'the',
  'and',
  'of',
  'in',
  'for',
  'from',
  'with',
  'into',
  'over',
  'under',
  'after',
  'before',
  'age',
  'end',
  'war',
  'wars',
  'secret',
  'final',
  'rise',
  'fall',
  'return',
  'world',
  'worlds',
  'universe',
  'jan',
  'feb',
  'mar',
  'apr',
  'may',
  'jun',
  'jul',
  'aug',
  'sep',
  'sept',
  'oct',
  'nov',
  'dec',
  'january',
  'february',
  'march',
  'april',
  'june',
  'july',
  'august',
  'september',
  'october',
  'november',
  'december',
  'www',
  'com',
  'net',
  'org',
  'tm',
  'inc',
  'llc',
  'ltd',
  'ratedt',
  'ratedm',
};

final RegExp _kExplicitCreditPattern = RegExp(
  r"\b(?:written\s+by|story\s*(?:&|and)\s*art\s+by|story\s+by|script\s*(?:by|:)|writer\s*:|author\s*:|by)\s+([A-Za-z][A-Za-z.\-' ]{2,40})",
  caseSensitive: false,
);

final RegExp _kWordPattern = RegExp(r"^[A-Za-z][A-Za-z.\-']*$");

String _toTitleCase(String input) {
  return input.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).map((word) {
    final lower = word.toLowerCase();
    if (lower.length <= 2 && lower.endsWith('.')) {
      return lower.toUpperCase();
    }
    return lower[0].toUpperCase() + lower.substring(1);
  }).join(' ');
}

String _cleanCandidate(String raw) {
  var cleaned = raw
      .replaceAll(RegExp(r'[®©™#@$%^*+=_~<>[\]{}()]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  // Trim trailing punctuation left over after stripping.
  cleaned = cleaned.replaceAll(RegExp(r'[,.;:!?/\\|•·\-]+$'), '').trim();
  return cleaned;
}

bool _isPlausiblePersonName(String candidate, Set<String> titleTokens) {
  final words = candidate
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  if (words.isEmpty || words.length > 4) {
    return false;
  }
  // Single words must be reasonably long and not noise/title tokens.
  if (words.length == 1 && words.first.length < 4) {
    return false;
  }

  var nonTitleMeaningful = 0;
  for (final word in words) {
    if (!_kWordPattern.hasMatch(word)) {
      return false;
    }
    final normalized = word.toLowerCase().replaceAll('.', '');
    if (normalized.length < 2) {
      return false;
    }
    if (_kCoverStopWords.contains(normalized)) {
      return false;
    }
    if (titleTokens.contains(normalized)) {
      return false;
    }
    nonTitleMeaningful++;
  }
  return nonTitleMeaningful >= 1;
}

/// Extracts the most likely comic author/writer name from OCR lines read off
/// the comic cover image.
String? extractAuthorFromOcrLines(
  List<OcrTextLine> lines, {
  String? comicTitle,
}) {
  if (lines.isEmpty) {
    return null;
  }

  final titleTokens = <String>{};
  if (comicTitle != null && comicTitle.trim().isNotEmpty) {
    for (final token in comicTitle.toLowerCase().split(RegExp(r'[^a-z0-9]+'))) {
      if (token.length >= 2) {
        titleTokens.add(token);
      }
    }
  }

  // Pass 1: Explicit credit cues ("WRITTEN BY ...", "BY ...", "STORY BY ...").
  for (final line in lines) {
    final match = _kExplicitCreditPattern.firstMatch(line.text);
    if (match == null) {
      continue;
    }
    final rawGroup = match.group(1) ?? '';
    // Split multi-creator credits like "Jonathan Hickman & Esad Ribic" and keep
    // the primary writer.
    final firstPart = rawGroup
        .split(RegExp(r'\s*(?:&|\band\b|•|·|\||/|,)\s*', caseSensitive: false))
        .first;
    final cleaned = _cleanCandidate(firstPart);
    if (_isPlausiblePersonName(cleaned, titleTokens)) {
      return _toTitleCase(cleaned);
    }
  }

  // Compute vertical bounds to reward top/bottom credit bars.
  var maxBottom = 0.0;
  for (final line in lines) {
    if (line.bottom > maxBottom) {
      maxBottom = line.bottom;
    }
  }

  // Pass 2: Score standalone creator names on the cover (e.g., "JONATHAN HICKMAN",
  // "HICKMAN • RIBIC", "BRIAN MICHAEL BENDIS").
  String? bestCandidate;
  var bestScore = -1;

  for (final line in lines) {
    // Split lines with common credit separators.
    final segments = line.text.split(RegExp(r'[•·|/]+|\s+-\s+|\s*&\s*'));
    final hasMultipleCreators = segments.length >= 2;

    for (var i = 0; i < segments.length; i++) {
      final cleaned = _cleanCandidate(segments[i]);
      if (!_isPlausiblePersonName(cleaned, titleTokens)) {
        continue;
      }

      final wordCount = cleaned.split(RegExp(r'\s+')).length;
      // Standalone single words are noisy unless part of a multi-creator bar.
      if (wordCount == 1 && !hasMultipleCreators) {
        continue;
      }

      var score = 0;
      if (wordCount == 2) {
        score += 40;
      } else if (wordCount == 3) {
        score += 35;
      } else if (wordCount == 1 && hasMultipleCreators) {
        score += 20;
      } else {
        score += 10;
      }

      // First creator in a credit bar is almost always the writer.
      if (hasMultipleCreators && i == 0) {
        score += 15;
      }

      // Credit bars usually sit in the top 30% or bottom 30% of comic covers.
      if (maxBottom > 0) {
        final centerY = (line.top + line.bottom) / 2.0;
        final ratio = centerY / maxBottom;
        if (ratio <= 0.30 || ratio >= 0.70) {
          score += 20;
        }
      }

      // Reward typical ALL-CAPS or Title Case comic credit typography.
      final isAllCaps = cleaned == cleaned.toUpperCase() && cleaned.length >= 4;
      final isTitleCase = cleaned
          .split(RegExp(r'\s+'))
          .every((w) => w.isNotEmpty && w[0] == w[0].toUpperCase());
      if (isAllCaps || isTitleCase) {
        score += 10;
      }

      if (score > bestScore) {
        bestScore = score;
        bestCandidate = _toTitleCase(cleaned);
      }
    }
  }

  return bestScore >= 30 ? bestCandidate : null;
}
