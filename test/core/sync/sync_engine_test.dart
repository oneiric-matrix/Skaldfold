import 'package:flutter_test/flutter_test.dart';
import 'package:skaldfold/core/sync/sync_engine.dart';

class _MemorySyncTransport implements SyncTransport {
  _MemorySyncTransport(this.stored);

  SyncSnapshot? stored;
  int pushCount = 0;

  @override
  Future<SyncSnapshot?> pull() async => stored;

  @override
  Future<void> push(SyncSnapshot snapshot) async {
    stored = snapshot;
    pushCount++;
  }
}

void main() {
  test('SyncSnapshot JSON round-trip preserves records and reading lists', () {
    final snapshot = SyncSnapshot(
      deviceId: 'ipad-1',
      records: {
        'issue1': SyncComicRecord(
          key: 'issue1',
          currentPage: 5,
          isCompleted: false,
          updatedAtUtc: DateTime.utc(2026, 2, 1, 12),
          readingDirection: 'rtl',
        ),
      },
      readingLists: {
        'Weekend': ['issue1'],
      },
    );

    final decoded = SyncSnapshot.decode(snapshot.encode());
    expect(decoded.deviceId, 'ipad-1');
    expect(decoded.records['issue1']?.currentPage, 5);
    expect(decoded.records['issue1']?.readingDirection, 'rtl');
    expect(decoded.readingLists['Weekend'], ['issue1']);
  });

  test('mergeSnapshots applies Last-Write-Wins and unions reading lists', () {
    final local = SyncSnapshot(
      deviceId: 'android',
      records: {
        'a': SyncComicRecord(
          key: 'a',
          currentPage: 3,
          isCompleted: false,
          updatedAtUtc: DateTime.utc(2026, 2, 1, 10),
        ),
        'b': SyncComicRecord(
          key: 'b',
          currentPage: 9,
          isCompleted: true,
          updatedAtUtc: DateTime.utc(2026, 2, 1, 15),
        ),
      },
      readingLists: {
        'Favorites': ['a'],
      },
    );

    final remote = SyncSnapshot(
      deviceId: 'ipad',
      records: {
        'a': SyncComicRecord(
          key: 'a',
          currentPage: 7,
          isCompleted: false,
          updatedAtUtc: DateTime.utc(2026, 2, 1, 12),
        ),
        'b': SyncComicRecord(
          key: 'b',
          currentPage: 2,
          isCompleted: false,
          updatedAtUtc: DateTime.utc(2026, 2, 1, 11),
        ),
        'c': SyncComicRecord(
          key: 'c',
          currentPage: 1,
          isCompleted: false,
          updatedAtUtc: DateTime.utc(2026, 2, 1, 9),
        ),
      },
      readingLists: {
        'Favorites': ['a', 'c'],
        'New': ['b'],
      },
    );

    final merged = mergeSnapshots(local, remote);
    expect(merged.records['a']?.currentPage, 7);
    expect(merged.records['b']?.currentPage, 9);
    expect(merged.records['c']?.currentPage, 1);
    expect(merged.readingLists['Favorites'], ['a', 'c']);
    expect(merged.readingLists['New'], ['b']);
  });

  test('SyncCoordinator prefers LAN peer and falls back to Drive appDataFolder',
      () async {
    final local = SyncSnapshot(
      deviceId: 'android',
      records: {
        'a': SyncComicRecord(
          key: 'a',
          currentPage: 2,
          isCompleted: false,
          updatedAtUtc: DateTime.utc(2026, 2, 1, 10),
        ),
      },
    );
    final lanRemote = SyncSnapshot(
      deviceId: 'ipad',
      records: {
        'a': SyncComicRecord(
          key: 'a',
          currentPage: 6,
          isCompleted: false,
          updatedAtUtc: DateTime.utc(2026, 2, 1, 12),
        ),
      },
    );

    final lan = _MemorySyncTransport(lanRemote);
    final drive = _MemorySyncTransport(null);
    final coordinator = SyncCoordinator(
      lanTransport: lan,
      driveAppDataTransport: drive,
    );

    final lanMerged = await coordinator.syncNow(local);
    expect(lanMerged.records['a']?.currentPage, 6);
    expect(lan.pushCount, 1);
    expect(drive.pushCount, 0);

    // When LAN has no peer snapshot, fall back to Drive appDataFolder.
    final fallbackLan = _MemorySyncTransport(null);
    final fallbackDrive = _MemorySyncTransport(lanRemote);
    final fallbackCoordinator = SyncCoordinator(
      lanTransport: fallbackLan,
      driveAppDataTransport: fallbackDrive,
    );

    final driveMerged = await fallbackCoordinator.syncNow(local);
    expect(driveMerged.records['a']?.currentPage, 6);
    expect(fallbackDrive.pushCount, 1);
  });
}
