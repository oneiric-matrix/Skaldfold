import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

/// Requests runtime storage permission on Android when needed to scan folders.
///
/// Returns `true` if access is granted (or not required on the current OS).
Future<bool> ensureFolderAccessPermission() async {
  if (kIsWeb || !Platform.isAndroid) {
    return true;
  }
  final manageStatus = await Permission.manageExternalStorage.status;
  if (manageStatus.isGranted) {
    return true;
  }
  final storageStatus = await Permission.storage.status;
  if (storageStatus.isGranted) {
    return true;
  }
  final requestedStorage = await Permission.storage.request();
  if (requestedStorage.isGranted) {
    return true;
  }
  final requestedManage = await Permission.manageExternalStorage.request();
  return requestedManage.isGranted;
}

/// Opens the native OS folder picker (Android SAF / iOS Files & iCloud Drive).
///
/// Returns the chosen directory path, or `null` if the user cancelled.
Future<String?> pickLocalFolderPath() async {
  return FilePicker.getDirectoryPath(
    dialogTitle: 'Select a folder containing .cbr or .cbz comics',
  );
}
