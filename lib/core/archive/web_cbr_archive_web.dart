import 'dart:js_interop';
import 'dart:typed_data';

import 'package:skaldfold/core/archive/comic_archive.dart';

@JS('skaldfoldUnrar.listEntries')
external JSPromise<JSArray<JSString>> _unrarListEntries(JSUint8Array bytes);

@JS('skaldfoldUnrar.readEntry')
external JSPromise<JSAny?> _unrarReadEntry(
  JSUint8Array bytes,
  JSString entryName,
);

/// In-memory `.cbr` (RAR4/RAR5) archive backed by self-hosted `node-unrar-js`
/// WebAssembly on Flutter Web (PWA).
class WebCbrComicArchive extends ComicArchive {
  WebCbrComicArchive(Uint8List bytes) : _bytes = bytes;

  final Uint8List _bytes;
  List<String>? _entries;

  @override
  Future<List<String>> listEntries() async {
    if (_entries != null) {
      return _entries!;
    }
    final jsList = await _unrarListEntries(_bytes.toJS).toDart;
    _entries = jsList.toDart.map((e) => e.toDart).toList();
    return _entries!;
  }

  @override
  Future<Uint8List> readEntry(String entryName) async {
    final result = await _unrarReadEntry(_bytes.toJS, entryName.toJS).toDart;
    if (result == null) {
      throw ComicArchiveException('Entry not found in CBR: $entryName');
    }
    return (result as JSUint8Array).toDart;
  }

  @override
  Future<void> close() async {
    _entries = null;
  }
}

ComicArchive createWebCbrArchive(Uint8List bytes) => WebCbrComicArchive(bytes);
