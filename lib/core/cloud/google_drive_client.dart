import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:skaldfold/core/cloud/cloud_source.dart';
import 'package:skaldfold/core/sync/sync_engine.dart';

const String kGoogleDriveFolderMimeType = 'application/vnd.google-apps.folder';
const String kSyncFileName = 'skaldfold-sync.json';

/// Exception thrown when a Google Drive REST API v3 call fails.
class GoogleDriveApiException implements Exception {
  const GoogleDriveApiException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  @override
  String toString() => 'GoogleDriveApiException($statusCode): $message';
}

/// Pure-Dart Google Drive REST API v3 client implementing [CloudFolderClient]
/// for in-app folder browsing and lazy comic downloads.
class GoogleDriveFolderClient implements CloudFolderClient {
  GoogleDriveFolderClient({
    required this.accessTokenProvider,
    this.onUnauthorized,
    http.Client? httpClient,
  }) : _client = httpClient ?? http.Client();

  final Future<String> Function() accessTokenProvider;
  final Future<void> Function()? onUnauthorized;
  final http.Client _client;

  Future<Map<String, String>> _authHeaders() async {
    final token = await accessTokenProvider();
    return {'Authorization': 'Bearer $token'};
  }

  Future<http.Response> _getWithAuthRetry(
    Uri uri, {
    Map<String, String>? extraHeaders,
  }) async {
    final headers = await _authHeaders();
    if (extraHeaders != null) {
      headers.addAll(extraHeaders);
    }
    var response = await _client.get(uri, headers: headers);
    if (response.statusCode == 401 && onUnauthorized != null) {
      await onUnauthorized!();
      final retryHeaders = await _authHeaders();
      if (extraHeaders != null) {
        retryHeaders.addAll(extraHeaders);
      }
      response = await _client.get(uri, headers: retryHeaders);
    }
    return response;
  }

  @override
  Future<List<CloudEntry>> listChildren(String folderId) async {
    final escapedId = folderId.replaceAll("'", r"\'");
    final results = <CloudEntry>[];
    String? pageToken;

    do {
      final query = folderId == 'sharedWithMe'
          ? "sharedWithMe = true and mimeType = '$kGoogleDriveFolderMimeType' and trashed = false"
          : "'$escapedId' in parents and trashed = false";
      final params = <String, String>{
        'q': query,
        'fields':
            'nextPageToken,files(id,name,mimeType,size,shortcutDetails(targetId,targetMimeType))',
        'pageSize': '1000',
        'supportsAllDrives': 'true',
        'includeItemsFromAllDrives': 'true',
        if (folderId != 'sharedWithMe') 'orderBy': 'folder,name',
      };
      if (pageToken != null && pageToken.isNotEmpty) {
        params['pageToken'] = pageToken;
      }

      final uri = Uri.https('www.googleapis.com', '/drive/v3/files', params);
      final response = await _getWithAuthRetry(uri);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw GoogleDriveApiException(response.statusCode, response.body);
      }
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      final files = (decoded['files'] as List<dynamic>? ?? const []);
      for (final raw in files) {
        final map = raw as Map<String, dynamic>;
        var id = map['id'] as String;
        var mime = map['mimeType'] as String?;
        if (mime == 'application/vnd.google-apps.shortcut') {
          final shortcut = map['shortcutDetails'] as Map<String, dynamic>?;
          if (shortcut != null) {
            final targetId = shortcut['targetId'] as String?;
            final targetMime = shortcut['targetMimeType'] as String?;
            if (targetId != null && targetId.isNotEmpty) {
              id = targetId;
              mime = targetMime ?? mime;
            }
          }
        }
        final sizeRaw = map['size'];
        results.add(
          CloudEntry(
            id: id,
            name: map['name'] as String,
            isFolder: mime == kGoogleDriveFolderMimeType,
            sizeBytes: sizeRaw == null ? 0 : (int.tryParse('$sizeRaw') ?? 0),
            mimeType: mime,
          ),
        );
      }
      pageToken = decoded['nextPageToken'] as String?;
    } while (pageToken != null && pageToken.isNotEmpty);

    return results;
  }

  @override
  Future<File> downloadFile(String fileId, File destination) async {
    final uri = Uri.https(
      'www.googleapis.com',
      '/drive/v3/files/$fileId',
      {'alt': 'media', 'supportsAllDrives': 'true'},
    );
    var request = http.Request('GET', uri);
    request.headers.addAll(await _authHeaders());
    var response = await _client.send(request);
    if (response.statusCode == 401 && onUnauthorized != null) {
      await response.stream.drain<void>();
      await onUnauthorized!();
      request = http.Request('GET', uri);
      request.headers.addAll(await _authHeaders());
      response = await _client.send(request);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final body = await response.stream.bytesToString();
      throw GoogleDriveApiException(response.statusCode, body);
    }
    await destination.parent.create(recursive: true);
    final sink = destination.openWrite();
    try {
      await response.stream.pipe(sink);
    } on Object {
      if (await destination.exists()) {
        await destination.delete();
      }
      rethrow;
    }
    return destination;
  }

  /// Downloads a file's raw bytes directly into memory (used on Web PWA for
  /// scan-time cover extraction without `dart:io` `File`).
  ///
  /// When [maxBytes] is provided, checks the file size via a cheap metadata
  /// request first and skips downloading (returning `null`) if the file exceeds
  /// [maxBytes], protecting mobile browsers from out-of-memory crashes.
  Future<List<int>?> downloadBytes(String fileId, {int? maxBytes}) async {
    if (maxBytes != null) {
      final metaUri = Uri.https(
        'www.googleapis.com',
        '/drive/v3/files/$fileId',
        {'fields': 'size', 'supportsAllDrives': 'true'},
      );
      final metaRes = await _getWithAuthRetry(metaUri);
      if (metaRes.statusCode >= 200 && metaRes.statusCode < 300) {
        final decoded = jsonDecode(metaRes.body) as Map<String, dynamic>;
        final size = int.tryParse('${decoded['size']}') ?? 0;
        if (size > maxBytes) {
          return null;
        }
      }
    }
    final uri = Uri.https(
      'www.googleapis.com',
      '/drive/v3/files/$fileId',
      {'alt': 'media', 'supportsAllDrives': 'true'},
    );
    final response = await _getWithAuthRetry(uri);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw GoogleDriveApiException(response.statusCode, response.body);
    }
    return response.bodyBytes;
  }

  /// Downloads only a byte range (`bytes=start-end`) from Google Drive, e.g.
  /// the first chunk of a `.cbr` or Central Directory of a `.cbz`.
  Future<List<int>> downloadRange(
    String fileId, {
    required int startByte,
    required int endByte,
  }) async {
    final uri = Uri.https(
      'www.googleapis.com',
      '/drive/v3/files/$fileId',
      {'alt': 'media', 'supportsAllDrives': 'true'},
    );
    final response = await _getWithAuthRetry(
      uri,
      extraHeaders: {'Range': 'bytes=$startByte-$endByte'},
    );
    if (response.statusCode != 200 && response.statusCode != 206) {
      throw GoogleDriveApiException(response.statusCode, response.body);
    }
    return response.bodyBytes;
  }
}

/// Zero-cost async sync transport storing `skaldfold-sync.json` inside the
/// user's private Google Drive `appDataFolder`.
class GoogleDriveAppDataSyncTransport implements SyncTransport {
  GoogleDriveAppDataSyncTransport({
    required this.accessTokenProvider,
    this.onUnauthorized,
    http.Client? httpClient,
  }) : _client = httpClient ?? http.Client();

  final Future<String> Function() accessTokenProvider;
  final Future<void> Function()? onUnauthorized;
  final http.Client _client;

  Future<Map<String, String>> _authHeaders() async {
    final token = await accessTokenProvider();
    return {'Authorization': 'Bearer $token'};
  }

  Future<http.Response> _getWithAuthRetry(Uri uri) async {
    var response = await _client.get(uri, headers: await _authHeaders());
    if (response.statusCode == 401 && onUnauthorized != null) {
      await onUnauthorized!();
      response = await _client.get(uri, headers: await _authHeaders());
    }
    return response;
  }

  Future<String?> _findSyncFileId() async {
    final uri = Uri.https('www.googleapis.com', '/drive/v3/files', {
      'spaces': 'appDataFolder',
      'q': "name = '$kSyncFileName' and trashed = false",
      'fields': 'files(id,name)',
      'pageSize': '1',
    });
    final response = await _getWithAuthRetry(uri);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw GoogleDriveApiException(response.statusCode, response.body);
    }
    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final files = (decoded['files'] as List<dynamic>? ?? const []);
    if (files.isEmpty) {
      return null;
    }
    return (files.first as Map<String, dynamic>)['id'] as String?;
  }

  @override
  Future<SyncSnapshot?> pull() async {
    final fileId = await _findSyncFileId();
    if (fileId == null) {
      return null;
    }
    final uri = Uri.https(
      'www.googleapis.com',
      '/drive/v3/files/$fileId',
      {'alt': 'media'},
    );
    final response = await _getWithAuthRetry(uri);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw GoogleDriveApiException(response.statusCode, response.body);
    }
    if (response.body.trim().isEmpty) {
      return null;
    }
    return SyncSnapshot.decode(response.body);
  }

  @override
  Future<void> push(SyncSnapshot snapshot) async {
    final existingId = await _findSyncFileId();
    final payload = snapshot.encode();
    final headers = await _authHeaders();

    if (existingId != null) {
      final uri = Uri.https(
        'www.googleapis.com',
        '/upload/drive/v3/files/$existingId',
        {'uploadType': 'media'},
      );
      final response = await _client.patch(
        uri,
        headers: {
          ...headers,
          'Content-Type': 'application/json; charset=UTF-8',
        },
        body: payload,
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw GoogleDriveApiException(response.statusCode, response.body);
      }
      return;
    }

    const boundary = 'skaldfold_sync_boundary';
    final metadata = jsonEncode({
      'name': kSyncFileName,
      'parents': ['appDataFolder'],
    });
    final multipartBody = [
      '--$boundary',
      'Content-Type: application/json; charset=UTF-8',
      '',
      metadata,
      '--$boundary',
      'Content-Type: application/json; charset=UTF-8',
      '',
      payload,
      '--$boundary--',
    ].join('\r\n');

    final uri = Uri.https(
      'www.googleapis.com',
      '/upload/drive/v3/files',
      {'uploadType': 'multipart'},
    );
    final response = await _client.post(
      uri,
      headers: {
        ...headers,
        'Content-Type': 'multipart/related; boundary=$boundary',
      },
      body: multipartBody,
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw GoogleDriveApiException(response.statusCode, response.body);
    }
  }
}
