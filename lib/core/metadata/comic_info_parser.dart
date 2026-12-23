import 'package:xml/xml.dart';

/// Parsed subset of `ComicInfo.xml` metadata from a `.cbz` or `.cbr` archive.
class ComicInfo {
  const ComicInfo({
    this.title,
    this.series,
    this.number,
    this.author,
    this.pageCount,
    this.frontCoverIndex,
  });

  final String? title;
  final String? series;
  final String? number;
  final String? author;
  final int? pageCount;
  final int? frontCoverIndex;

  /// Parses [xmlContent] into a [ComicInfo] instance.
  ///
  /// Returns `null` if [xmlContent] is empty or cannot be parsed as valid XML.
  static ComicInfo? tryParse(String xmlContent) {
    final trimmed = xmlContent.trim();
    if (trimmed.isEmpty) {
      return null;
    }

    final XmlDocument document;
    try {
      document = XmlDocument.parse(trimmed);
    } on XmlException {
      return null;
    }

    final root = document.rootElement;
    final title = _readText(root, 'Title');
    final series = _readText(root, 'Series');
    final number = _readText(root, 'Number');
    final author = _readText(root, 'Writer') ??
        _readText(root, 'Penciller') ??
        _readText(root, 'Inker') ??
        _readText(root, 'Colorist');
    final pageCount = _readInt(root, 'PageCount');
    final frontCoverIndex = _readFrontCoverIndex(root);

    return ComicInfo(
      title: title,
      series: series,
      number: number,
      author: author,
      pageCount: pageCount,
      frontCoverIndex: frontCoverIndex,
    );
  }

  static String? _readText(XmlElement parent, String tagName) {
    final element = parent.findElements(tagName).firstOrNull;
    if (element == null) {
      return null;
    }
    final value = element.innerText.trim();
    return value.isEmpty ? null : value;
  }

  static int? _readInt(XmlElement parent, String tagName) {
    final raw = _readText(parent, tagName);
    if (raw == null) {
      return null;
    }
    return int.tryParse(raw);
  }

  static int? _readFrontCoverIndex(XmlElement root) {
    final pagesElement = root.findElements('Pages').firstOrNull;
    if (pagesElement == null) {
      return null;
    }
    for (final page in pagesElement.findElements('Page')) {
      final type = page.getAttribute('Type')?.trim().toLowerCase();
      if (type == 'frontcover') {
        final imageAttr = page.getAttribute('Image')?.trim();
        if (imageAttr != null) {
          final index = int.tryParse(imageAttr);
          if (index != null && index >= 0) {
            return index;
          }
        }
      }
    }
    return null;
  }
}
