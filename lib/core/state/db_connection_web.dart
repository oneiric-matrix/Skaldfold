// ignore: deprecated_member_use
import 'package:drift/web.dart';
import 'package:skaldfold/data/db/app_database.dart';

/// Opens the persistent browser database for Flutter Web (PWA).
AppDatabase openDefaultAppDatabase() {
  return AppDatabase(
    // ignore: deprecated_member_use
    WebDatabase.withStorage(DriftWebStorage.indexedDb('skaldfold')),
  );
}
