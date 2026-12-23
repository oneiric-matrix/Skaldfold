import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:skaldfold/core/archive/comic_archive.dart';

/// Android RAR4 `.cbr` backend backed by `com.github.junrar:junrar` over a
/// background-threaded Kotlin `MethodChannel`.
class PlatformRarBackend implements RarBackend {
  PlatformRarBackend({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('com.oneiricmatrix.skaldfold/rar');

  final MethodChannel _channel;

  @override
  Future<List<String>> listEntries(String filePath) async {
    try {
      final result = await _channel.invokeMethod<List<Object?>>(
        'listEntries',
        {'filePath': filePath},
      );
      return (result ?? const []).whereType<String>().toList();
    } on PlatformException catch (e) {
      throw ComicArchiveException(e.message ?? 'Failed to list CBR entries.');
    } on MissingPluginException {
      throw const ComicArchiveException(
        'Native RAR backend is not available on this platform yet.',
      );
    }
  }

  @override
  Future<Uint8List> readEntry(String filePath, String entryName) async {
    try {
      final result = await _channel.invokeMethod<Uint8List>(
        'readEntry',
        {'filePath': filePath, 'entryName': entryName},
      );
      if (result == null) {
        throw ComicArchiveException('Entry returned no data: $entryName');
      }
      return result;
    } on PlatformException catch (e) {
      throw ComicArchiveException(e.message ?? 'Failed to read CBR entry.');
    } on MissingPluginException {
      throw const ComicArchiveException(
        'Native RAR backend is not available on this platform yet.',
      );
    }
  }

  @override
  Future<void> close() async {}
}

/// Returns the default [RarBackend] for the current runtime platform.
RarBackend defaultRarBackend() {
  if (!kIsWeb && Platform.isAndroid) {
    return PlatformRarBackend();
  }
  return const UnimplementedRarBackend();
}
