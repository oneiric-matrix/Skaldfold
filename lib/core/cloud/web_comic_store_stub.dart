import 'dart:typed_data';

/// Native stub — native targets store cached archives on the filesystem via
/// `LruCacheManager`.
Future<void> saveWebArchive(int comicId, Uint8List bytes) async {}

Future<Uint8List?> readWebArchive(int comicId) async => null;

Future<bool> hasWebArchive(int comicId) async => false;

Future<void> deleteWebArchive(int comicId) async {}
