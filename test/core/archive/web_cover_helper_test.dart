import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:skaldfold/core/archive/web_cover_helper.dart';

void main() {
  test('tryTruncateRar4ToFirstImage slices RAR4 prefix at first image + ENDARC',
      () {
    final nameBytes = utf8.encode('cover.jpg');
    final payload = [1, 2, 3, 4, 5, 6, 7, 8];
    final headSize = 32 + nameBytes.length;
    final builder = BytesBuilder()
      // RAR4 magic (7 bytes)
      ..add([0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x00])
      // MAIN_HEAD (13 bytes, type=0x73)
      ..add([0x00, 0x00, 0x73, 0x00, 0x00, 0x0D, 0x00, 0, 0, 0, 0, 0, 0])
      // FILE_HEAD (type=0x74)
      ..add([
        0x00, 0x00, // crc
        0x74, // type
        0x00, 0x80, // flags (add_size set)
        headSize & 0xFF, (headSize >> 8) & 0xFF,
        payload.length, 0, 0, 0, // packSize
        payload.length, 0, 0, 0, // unpSize
        0, // hostOS
        0, 0, 0, 0, // crc32
        0, 0, 0, 0, // ftime
        29, // unpVer
        0x30, // method STORE
        nameBytes.length & 0xFF, (nameBytes.length >> 8) & 0xFF,
        0, 0, 0, 0, // attr
      ])
      ..add(nameBytes)
      ..add(payload)
      // Trailing truncated bytes from second entry
      ..add([0xAA, 0xBB, 0xCC, 0xDD]);

    final truncated = tryTruncateRar4ToFirstImage(builder.toBytes());
    expect(truncated, isNotNull);
    final expectedDataEnd = 7 + 13 + headSize + payload.length;
    expect(truncated!.length, expectedDataEnd + 7);
    expect(
      truncated.sublist(expectedDataEnd),
      [0xC4, 0x3D, 0x7B, 0x00, 0x40, 0x07, 0x00],
    );
  });

  test('tryTruncateRar4ToFirstImage returns null for non-RAR4 or incomplete entry',
      () {
    expect(tryTruncateRar4ToFirstImage(Uint8List.fromList([1, 2, 3])), isNull);

    final nameBytes = utf8.encode('cover.jpg');
    final headSize = 32 + nameBytes.length;
    final incomplete = BytesBuilder()
      ..add([0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x00])
      ..add([
        0x00, 0x00, 0x74, 0x00, 0x80,
        headSize & 0xFF, (headSize >> 8) & 0xFF,
        0x00, 0x10, 0x00, 0x00, // packSize = 4096 (exceeds buffer)
        0x00, 0x10, 0x00, 0x00,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 29, 0x30,
        nameBytes.length & 0xFF, (nameBytes.length >> 8) & 0xFF,
        0, 0, 0, 0,
      ])
      ..add(nameBytes)
      ..add([1, 2, 3]);

    expect(tryTruncateRar4ToFirstImage(incomplete.toBytes()), isNull);
  });
}
