import 'dart:typed_data';

/// Result returned by streaming a Web archive directly into IndexedDB.
class WebDownloadResult {
  const WebDownloadResult({
    required this.ok,
    required this.statusCode,
    required this.sizeBytes,
  });

  final bool ok;
  final int statusCode;
  final int sizeBytes;
}

/// Native stub — native targets store cached archives on the filesystem via
/// `LruCacheManager`.
Future<void> saveWebArchive(int comicId, Uint8List bytes) async {}

Future<Uint8List?> readWebArchive(int comicId) async => null;

Future<Uint8List?> readWebArchiveHead(int comicId, int maxBytes) async => null;

Future<bool> hasWebArchive(int comicId) async => false;

Future<void> deleteWebArchive(int comicId) async {}

Future<WebDownloadResult> downloadWebArchiveToIdb({
  required int comicId,
  required String url,
  required String accessToken,
  void Function(double fraction)? onProgress,
}) async {
  return const WebDownloadResult(ok: false, statusCode: 0, sizeBytes: 0);
}
