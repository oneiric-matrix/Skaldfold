import 'package:path/path.dart' as p;

/// Structured components extracted from a comic archive filename.
class ParsedComicFilename {
  const ParsedComicFilename({
    required this.title,
    this.year,
    this.issueNumber,
  });

  final String title;
  final int? year;
  final String? issueNumber;
}

final RegExp _kYearPattern = RegExp(r'\b(19\d{2}|20\d{2})\b');
final RegExp _kBracketedTag = RegExp(r'[\(\[][^\)\]]*[\)\]]');
final RegExp _kIssuePattern = RegExp(r'(?:#|issue\s+|vol\.?\s*)(\d{1,4})\b', caseSensitive: false);

/// Parses a comic filename such as
/// `Secret Wars (2016) (digital) (Minutemen-Slayer).cbr` into a clean title,
/// release year, and optional issue number.
ParsedComicFilename parseComicFilename(String filePathOrName) {
  final rawBase = p.basenameWithoutExtension(filePathOrName);
  final normalized = rawBase.replaceAll(RegExp(r'[_]+'), ' ').trim();

  // Extract 4-digit release year before stripping parenthetical tags.
  int? year;
  final yearMatch = _kYearPattern.firstMatch(normalized);
  if (yearMatch != null) {
    year = int.tryParse(yearMatch.group(1)!);
  }

  // Strip parenthetical/bracketed noise like `(digital)`, `(Minutemen-Slayer)`, `[HD]`.
  var cleaned = normalized.replaceAll(_kBracketedTag, ' ');

  // Extract optional issue/volume number.
  String? issueNumber;
  final issueMatch = _kIssuePattern.firstMatch(cleaned);
  if (issueMatch != null) {
    issueNumber = issueMatch.group(1);
    cleaned = cleaned.replaceRange(issueMatch.start, issueMatch.end, ' ');
  }

  // Clean stray trailing hyphens, years outside brackets, and collapse spaces.
  if (year != null) {
    cleaned = cleaned.replaceAll(RegExp('\\b$year\\b'), ' ');
  }
  cleaned = cleaned
      .replaceAll(RegExp(r'[-]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  final title = cleaned.isEmpty ? normalized : cleaned;
  return ParsedComicFilename(
    title: title,
    year: year,
    issueNumber: issueNumber,
  );
}
