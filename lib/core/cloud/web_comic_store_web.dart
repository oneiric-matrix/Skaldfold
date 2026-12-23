import 'dart:js_interop';
import 'dart:js_interop_unsafe';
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

@JS('skaldfoldBlobStore.put')
external JSPromise<JSAny?> _blobPut(JSString key, JSUint8Array bytes);

@JS('skaldfoldBlobStore.get')
external JSPromise<JSAny?> _blobGet(JSString key);

@JS('skaldfoldBlobStore.getSlice')
external JSPromise<JSAny?> _blobGetSlice(JSString key, JSNumber maxBytes);

@JS('skaldfoldBlobStore.has')
external JSPromise<JSBoolean> _blobHas(JSString key);

@JS('skaldfoldBlobStore.del')
external JSPromise<JSAny?> _blobDel(JSString key);

@JS('skaldfoldBlobStore.downloadToIdb')
external JSPromise<JSObject> _blobDownloadToIdb(
  JSString key,
  JSString url,
  JSString token,
  JSFunction? onProgress,
);

/// Saves downloaded comic archive bytes directly into browser IndexedDB.
Future<void> saveWebArchive(int comicId, Uint8List bytes) async {
  await _blobPut('$comicId'.toJS, bytes.toJS).toDart;
}

/// Reads previously cached comic archive bytes from browser IndexedDB.
Future<Uint8List?> readWebArchive(int comicId) async {
  final result = await _blobGet('$comicId'.toJS).toDart;
  if (result == null) {
    return null;
  }
  return (result as JSUint8Array).toDart;
}

/// Reads only the first [maxBytes] bytes of a cached archive without loading
/// the full file into Dart/JS memory.
Future<Uint8List?> readWebArchiveHead(int comicId, int maxBytes) async {
  final result = await _blobGetSlice('$comicId'.toJS, maxBytes.toJS).toDart;
  if (result == null) {
    return null;
  }
  return (result as JSUint8Array).toDart;
}

/// Returns `true` when [comicId] is cached in browser IndexedDB without
/// reading the archive payload into memory.
Future<bool> hasWebArchive(int comicId) async {
  final exists = await _blobHas('$comicId'.toJS).toDart;
  return exists.toDart;
}

/// Deletes a cached comic archive from browser IndexedDB.
Future<void> deleteWebArchive(int comicId) async {
  await _blobDel('$comicId'.toJS).toDart;
}

/// Streams a comic directly from [url] into IndexedDB as a `Blob`, avoiding
/// Dart `BytesBuilder` / `takeBytes()` heap duplication and iPad Safari OOM.
Future<WebDownloadResult> downloadWebArchiveToIdb({
  required int comicId,
  required String url,
  required String accessToken,
  void Function(double fraction)? onProgress,
}) async {
  final jsCallback = onProgress != null
      ? ((JSNumber fraction) {
          onProgress(fraction.toDartDouble);
        }).toJS
      : null;
  final obj = await _blobDownloadToIdb(
    '$comicId'.toJS,
    url.toJS,
    accessToken.toJS,
    jsCallback,
  ).toDart;
  final ok = (obj['ok'] as JSBoolean?)?.toDart ?? false;
  final status = ((obj['status'] as JSNumber?)?.toDartDouble ?? 0).round();
  final size = ((obj['size'] as JSNumber?)?.toDartDouble ?? 0).round();
  return WebDownloadResult(ok: ok, statusCode: status, sizeBytes: size);
}
