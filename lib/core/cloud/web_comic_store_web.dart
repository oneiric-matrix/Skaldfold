import 'dart:js_interop';
import 'dart:typed_data';

@JS('skaldfoldBlobStore.put')
external JSPromise<JSAny?> _blobPut(JSString key, JSUint8Array bytes);

@JS('skaldfoldBlobStore.get')
external JSPromise<JSAny?> _blobGet(JSString key);

@JS('skaldfoldBlobStore.del')
external JSPromise<JSAny?> _blobDel(JSString key);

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

/// Returns `true` when [comicId] is cached in browser IndexedDB.
Future<bool> hasWebArchive(int comicId) async {
  final bytes = await readWebArchive(comicId);
  return bytes != null && bytes.isNotEmpty;
}

/// Deletes a cached comic archive from browser IndexedDB.
Future<void> deleteWebArchive(int comicId) async {
  await _blobDel('$comicId'.toJS).toDart;
}
