import 'dart:convert';

/// Lightweight per-comic progress record synced across devices.
class SyncComicRecord {
  const SyncComicRecord({
    required this.key,
    required this.currentPage,
    required this.isCompleted,
    required this.updatedAtUtc,
    this.readingDirection,
  });

  final String key;
  final int currentPage;
  final bool isCompleted;
  final DateTime updatedAtUtc;
  final String? readingDirection;

  Map<String, dynamic> toJson() => {
        'key': key,
        'currentPage': currentPage,
        'isCompleted': isCompleted,
        'updatedAtUtc': updatedAtUtc.toUtc().toIso8601String(),
        if (readingDirection != null) 'readingDirection': readingDirection,
      };

  factory SyncComicRecord.fromJson(Map<String, dynamic> json) {
    return SyncComicRecord(
      key: json['key'] as String,
      currentPage: json['currentPage'] as int,
      isCompleted: json['isCompleted'] as bool,
      updatedAtUtc: DateTime.parse(json['updatedAtUtc'] as String).toUtc(),
      readingDirection: json['readingDirection'] as String?,
    );
  }
}

/// Synced snapshot stored as `skaldfold-sync.json` in Google Drive
/// `appDataFolder` or exchanged over LAN P2P (`_skaldfold._tcp` mDNS).
class SyncSnapshot {
  const SyncSnapshot({
    this.version = 1,
    required this.deviceId,
    required this.records,
    this.readingLists = const {},
  });

  final int version;
  final String deviceId;
  final Map<String, SyncComicRecord> records;
  final Map<String, List<String>> readingLists;

  Map<String, dynamic> toJson() => {
        'version': version,
        'deviceId': deviceId,
        'records': records.map((k, v) => MapEntry(k, v.toJson())),
        'readingLists': readingLists,
      };

  String encode() => jsonEncode(toJson());

  factory SyncSnapshot.fromJson(Map<String, dynamic> json) {
    final rawRecords = (json['records'] as Map<String, dynamic>? ?? const {});
    final rawLists =
        (json['readingLists'] as Map<String, dynamic>? ?? const {});
    return SyncSnapshot(
      version: json['version'] as int? ?? 1,
      deviceId: json['deviceId'] as String,
      records: rawRecords.map(
        (k, v) => MapEntry(
          k,
          SyncComicRecord.fromJson(v as Map<String, dynamic>),
        ),
      ),
      readingLists: rawLists.map(
        (k, v) => MapEntry(k, (v as List<dynamic>).cast<String>()),
      ),
    );
  }

  static SyncSnapshot decode(String raw) =>
      SyncSnapshot.fromJson(jsonDecode(raw) as Map<String, dynamic>);
}

/// Last-Write-Wins (LWW) merge between [local] and [remote] snapshots.
SyncSnapshot mergeSnapshots(SyncSnapshot local, SyncSnapshot remote) {
  final mergedRecords = Map<String, SyncComicRecord>.from(local.records);
  for (final entry in remote.records.entries) {
    final existing = mergedRecords[entry.key];
    if (existing == null ||
        entry.value.updatedAtUtc.isAfter(existing.updatedAtUtc)) {
      mergedRecords[entry.key] = entry.value;
    }
  }

  final mergedLists = <String, List<String>>{
    for (final entry in local.readingLists.entries)
      entry.key: List<String>.from(entry.value),
  };
  for (final entry in remote.readingLists.entries) {
    final existing = mergedLists[entry.key];
    if (existing == null) {
      mergedLists[entry.key] = List<String>.from(entry.value);
    } else {
      for (final item in entry.value) {
        if (!existing.contains(item)) {
          existing.add(item);
        }
      }
    }
  }

  return SyncSnapshot(
    version: local.version >= remote.version ? local.version : remote.version,
    deviceId: local.deviceId,
    records: mergedRecords,
    readingLists: mergedLists,
  );
}

/// Transport interface for \$0/mo sync (LAN mDNS peer or Drive appDataFolder).
abstract class SyncTransport {
  Future<SyncSnapshot?> pull();
  Future<void> push(SyncSnapshot snapshot);
}

/// Coordinates \$0/mo sync preferring a same-Wi-Fi LAN peer and falling back
/// to Google Drive `appDataFolder`.
class SyncCoordinator {
  SyncCoordinator({
    this.lanTransport,
    this.driveAppDataTransport,
  });

  final SyncTransport? lanTransport;
  final SyncTransport? driveAppDataTransport;

  Future<SyncSnapshot> syncNow(SyncSnapshot local) async {
    var merged = local;

    final lan = lanTransport;
    if (lan != null) {
      final remote = await lan.pull();
      if (remote != null) {
        merged = mergeSnapshots(merged, remote);
        await lan.push(merged);
        return merged;
      }
    }

    final drive = driveAppDataTransport;
    if (drive != null) {
      final remote = await drive.pull();
      if (remote != null) {
        merged = mergeSnapshots(merged, remote);
      }
      await drive.push(merged);
    }

    return merged;
  }
}
