import 'dart:typed_data';

import 'package:skaldfold/core/archive/comic_archive.dart';

/// Native stub — native targets use `PlatformRarBackend` (`junrar` on Android).
ComicArchive createWebCbrArchive(Uint8List bytes) {
  throw const ComicArchiveException(
    'Web WASM RAR backend is only available in browser builds.',
  );
}
