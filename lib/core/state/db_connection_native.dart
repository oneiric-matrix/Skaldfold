import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:skaldfold/data/db/app_database.dart';

/// Opens the persistent on-device SQLite database for native targets.
AppDatabase openDefaultAppDatabase() {
  return AppDatabase(
    LazyDatabase(() async {
      final dir = await getApplicationDocumentsDirectory();
      final file = File(p.join(dir.path, 'skaldfold.sqlite'));
      return NativeDatabase.createInBackground(file);
    }),
  );
}
