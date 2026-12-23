import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:skaldfold/core/archive/platform_rar_backend.dart';
import 'package:skaldfold/core/metadata/comic_info_parser.dart';
import 'package:skaldfold/core/metadata/cover_selector.dart';

/// Supported comic archive container formats.
enum ComicArchiveFormat {
  cbz,
  cbrRar4,
  cbrRar5,
}

/// Exception thrown when opening or reading a comic archive fails.
class ComicArchiveException implements Exception {
  const ComicArchiveException(this.message);

  final String message;

  @override
  String toString() => 'ComicArchiveException: $message';
}

/// Detects the archive format using magic bytes first, then file extension.
ComicArchiveFormat detectArchiveFormat(
  String filePath, {
  List<int>? headerBytes,
}) {
  if (headerBytes != null && headerBytes.length >= 4) {
    // ZIP signature: PK\x03\x04
    if (headerBytes[0] == 0x50 &&
        headerBytes[1] == 0x4B &&
        headerBytes[2] == 0x03 &&
        headerBytes[3] == 0x04) {
      return ComicArchiveFormat.cbz;
    }

    // RAR signatures: Rar!\x1A\x07\x00 (RAR4) or Rar!\x1A\x07\x01\x00 (RAR5)
    if (headerBytes.length >= 7 &&
        headerBytes[0] == 0x52 &&
        headerBytes[1] == 0x61 &&
        headerBytes[2] == 0x72 &&
        headerBytes[3] == 0x21 &&
        headerBytes[4] == 0x1A &&
        headerBytes[5] == 0x07) {
      if (headerBytes.length >= 8 &&
          headerBytes[6] == 0x01 &&
          headerBytes[7] == 0x00) {
        return ComicArchiveFormat.cbrRar5;
      }
      if (headerBytes[6] == 0x00) {
        return ComicArchiveFormat.cbrRar4;
      }
    }
  }

  final ext = p.extension(filePath).toLowerCase();
  switch (ext) {
    case '.cbz':
    case '.zip':
      return ComicArchiveFormat.cbz;
    case '.cbr':
    case '.rar':
      return ComicArchiveFormat.cbrRar5;
    default:
      throw ComicArchiveException('Unsupported archive format: $filePath');
  }
}

/// Abstract backend for native RAR4/RAR5 extraction (`libunrar` via Dart FFI).
abstract class RarBackend {
  Future<List<String>> listEntries(String filePath);
  Future<Uint8List> readEntry(String filePath, String entryName);
  Future<void> close();
}

/// Default backend stub used when native `libunrar` binaries are not bundled.
class UnimplementedRarBackend implements RarBackend {
  const UnimplementedRarBackend();

  @override
  Future<List<String>> listEntries(String filePath) async {
    throw const ComicArchiveException(
      'Native libunrar FFI backend is not bundled for this target yet.',
    );
  }

  @override
  Future<Uint8List> readEntry(String filePath, String entryName) async {
    throw const ComicArchiveException(
      'Native libunrar FFI backend is not bundled for this target yet.',
    );
  }

  @override
  Future<void> close() async {}
}

/// Common interface for reading comic pages and metadata from `.cbz`/`.cbr`.
abstract class ComicArchive {
  Future<List<String>> listEntries();
  Future<Uint8List> readEntry(String entryName);
  Future<void> close();

  /// Returns readable page image entry names in natural sort order.
  Future<List<String>> sortedPageEntries() async {
    return sortedImageEntries(await listEntries());
  }

  /// Parses `ComicInfo.xml` if present in the archive (case-insensitive).
  Future<ComicInfo?> readComicInfo() async {
    final entries = await listEntries();
    final xmlEntry = entries
        .where(
          (e) => p.posix.basename(e.replaceAll('\\', '/')).toLowerCase() ==
              'comicinfo.xml',
        )
        .firstOrNull;
    if (xmlEntry == null) {
      return null;
    }
    final bytes = await readEntry(xmlEntry);
    return ComicInfo.tryParse(utf8.decode(bytes, allowMalformed: true));
  }

  /// Reads cover image bytes using Skaldfold's 4-tier cover selection strategy.
  /// Returns `null` when the archive contains no readable images.
  Future<Uint8List?> readCoverBytes({ComicInfo? comicInfo}) async {
    final entries = await listEntries();
    final info = comicInfo ?? await readComicInfo();
    final coverEntry = selectCoverEntry(
      entries,
      frontCoverIndex: info?.frontCoverIndex,
    );
    if (coverEntry == null) {
      return null;
    }
    return readEntry(coverEntry);
  }
}

/// In-memory `.cbz` (ZIP) implementation used on Flutter Web (PWA) where
/// `dart:io` filesystems are unavailable.
class MemoryCbzComicArchive extends ComicArchive {
  MemoryCbzComicArchive(Uint8List bytes) : _bytes = bytes;

  final Uint8List _bytes;
  Archive? _archive;

  Archive _ensureOpen() {
    if (_archive != null) {
      return _archive!;
    }
    try {
      _archive = ZipDecoder().decodeBytes(_bytes);
    } on Object catch (e) {
      throw ComicArchiveException('Failed to decode CBZ archive: $e');
    }
    return _archive!;
  }

  @override
  Future<List<String>> listEntries() async {
    return _ensureOpen().files.where((f) => f.isFile).map((f) => f.name).toList();
  }

  @override
  Future<Uint8List> readEntry(String entryName) async {
    final entry = _ensureOpen().findFile(entryName);
    if (entry == null || !entry.isFile) {
      throw ComicArchiveException('Entry not found in CBZ: $entryName');
    }
    return entry.content;
  }

  @override
  Future<void> close() async {
    _archive = null;
  }
}

/// `.cbz` (ZIP) implementation backed by `package:archive`.
class CbzComicArchive extends ComicArchive {
  CbzComicArchive(this.filePath);

  final String filePath;
  Archive? _archive;

  Future<Archive> _ensureOpen() async {
    if (_archive != null) {
      return _archive!;
    }
    final file = File(filePath);
    if (!await file.exists()) {
      throw ComicArchiveException('Archive not found: $filePath');
    }
    final bytes = await file.readAsBytes();
    try {
      _archive = ZipDecoder().decodeBytes(bytes);
    } on Object catch (e) {
      throw ComicArchiveException('Failed to decode CBZ archive: $e');
    }
    return _archive!;
  }

  @override
  Future<List<String>> listEntries() async {
    final archive = await _ensureOpen();
    return archive.files.where((f) => f.isFile).map((f) => f.name).toList();
  }

  @override
  Future<Uint8List> readEntry(String entryName) async {
    final archive = await _ensureOpen();
    final entry = archive.findFile(entryName);
    if (entry == null || !entry.isFile) {
      throw ComicArchiveException('Entry not found in CBZ: $entryName');
    }
    return entry.content;
  }

  @override
  Future<void> close() async {
    _archive = null;
  }
}

/// `.cbr` (RAR4/RAR5) implementation delegating to a pluggable [RarBackend].
class CbrComicArchive extends ComicArchive {
  CbrComicArchive(
    this.filePath, {
    RarBackend? backend,
  }) : _backend = backend ?? const UnimplementedRarBackend();

  final String filePath;
  final RarBackend _backend;

  @override
  Future<List<String>> listEntries() => _backend.listEntries(filePath);

  @override
  Future<Uint8List> readEntry(String entryName) =>
      _backend.readEntry(filePath, entryName);

  @override
  Future<void> close() => _backend.close();
}

/// Opens a `.cbz` or `.cbr` archive, detecting format by magic bytes first.
Future<ComicArchive> openComicArchive(
  String filePath, {
  RarBackend? rarBackend,
}) async {
  final file = File(filePath);
  List<int>? header;
  if (await file.exists()) {
    final raf = await file.open();
    try {
      header = await raf.read(8);
    } finally {
      await raf.close();
    }
  }

  final format = detectArchiveFormat(filePath, headerBytes: header);
  return switch (format) {
    ComicArchiveFormat.cbz => CbzComicArchive(filePath),
    ComicArchiveFormat.cbrRar4 ||
    ComicArchiveFormat.cbrRar5 =>
      CbrComicArchive(filePath, backend: rarBackend ?? defaultRarBackend()),
  };
}
