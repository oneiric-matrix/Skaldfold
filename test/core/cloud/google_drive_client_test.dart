import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:skaldfold/core/cloud/google_drive_client.dart';
import 'package:skaldfold/core/sync/sync_engine.dart';

void main() {
  test('GoogleDriveFolderClient lists folders/files and downloads bytes',
      () async {
    final mock = MockClient((request) async {
      expect(request.headers['Authorization'], 'Bearer tok_123');
      if (request.url.queryParameters['alt'] == 'media') {
        return http.Response.bytes([7, 8, 9], 200);
      }
      return http.Response(
        jsonEncode({
          'files': [
            {
              'id': 'f1',
              'name': 'Comics',
              'mimeType': kGoogleDriveFolderMimeType,
            },
            {
              'id': 'f2',
              'name': 'issue1.cbz',
              'mimeType': 'application/octet-stream',
              'size': '1024',
            },
          ],
        }),
        200,
      );
    });

    final client = GoogleDriveFolderClient(
      accessTokenProvider: () async => 'tok_123',
      httpClient: mock,
    );

    final children = await client.listChildren('root');
    expect(children.length, 2);
    expect(children[0].isFolder, isTrue);
    expect(children[1].sizeBytes, 1024);

    final tempDir =
        await Directory.systemTemp.createTemp('skaldfold_drive_test_');
    try {
      final dest = File(p.join(tempDir.path, 'issue1.cbz'));
      final downloaded = await client.downloadFile('f2', dest);
      expect(await downloaded.readAsBytes(), [7, 8, 9]);
    } finally {
      await tempDir.delete(recursive: true);
    }
  });

  test('GoogleDriveFolderClient throws GoogleDriveApiException on HTTP error',
      () async {
    final mock = MockClient((_) async => http.Response('forbidden', 403));
    final client = GoogleDriveFolderClient(
      accessTokenProvider: () async => 'bad',
      httpClient: mock,
    );
    await expectLater(
      client.listChildren('root'),
      throwsA(isA<GoogleDriveApiException>()),
    );
  });

  test('GoogleDriveAppDataSyncTransport handles absent pull, create, and update',
      () async {
    String? storedJson;
    var existingId = false;

    final mock = MockClient((request) async {
      if (request.method == 'GET' &&
          request.url.queryParameters['spaces'] == 'appDataFolder') {
        return http.Response(
          jsonEncode({
            'files': existingId
                ? [
                    {'id': 'sync_1', 'name': kSyncFileName},
                  ]
                : [],
          }),
          200,
        );
      }
      if (request.method == 'GET' &&
          request.url.queryParameters['alt'] == 'media') {
        return http.Response(storedJson ?? '', 200);
      }
      if (request.method == 'POST') {
        existingId = true;
        final parts = request.body.split('\r\n\r\n');
        storedJson = parts.last.split('\r\n--').first;
        return http.Response(jsonEncode({'id': 'sync_1'}), 200);
      }
      if (request.method == 'PATCH') {
        storedJson = request.body;
        return http.Response(jsonEncode({'id': 'sync_1'}), 200);
      }
      return http.Response('unexpected', 500);
    });

    final transport = GoogleDriveAppDataSyncTransport(
      accessTokenProvider: () async => 'tok',
      httpClient: mock,
    );

    expect(await transport.pull(), isNull);

    final snap1 = SyncSnapshot(
      deviceId: 'android',
      records: {
        'c1': SyncComicRecord(
          key: 'c1',
          currentPage: 4,
          isCompleted: false,
          updatedAtUtc: DateTime.utc(2026, 3, 1),
        ),
      },
    );
    await transport.push(snap1); // POST create
    final pulled1 = await transport.pull();
    expect(pulled1?.records['c1']?.currentPage, 4);

    final snap2 = SyncSnapshot(
      deviceId: 'ipad',
      records: {
        'c1': SyncComicRecord(
          key: 'c1',
          currentPage: 9,
          isCompleted: true,
          updatedAtUtc: DateTime.utc(2026, 3, 2),
        ),
      },
    );
    await transport.push(snap2); // PATCH update
    final pulled2 = await transport.pull();
    expect(pulled2?.records['c1']?.currentPage, 9);
    expect(pulled2?.records['c1']?.isCompleted, isTrue);
  });
}
