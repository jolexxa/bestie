import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:win32_dart/src/bindings/file_identity.dart';
import 'package:win32_dart/src/text.dart';
import 'package:win32_dart/src/win32_handle.dart';

/// Identifies a file or directory by volume and file index.
String? windowsFileIdentity(String path) {
  final handle = Win32Handle(
    withWideString(
      path,
      (name) => CreateFileW(
        name,
        0,
        FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
        nullptr,
        OPEN_EXISTING,
        FILE_FLAG_BACKUP_SEMANTICS,
        nullptr,
      ),
    ),
  );
  if (!handle.isValid) return null;
  try {
    return using((arena) {
      final info = arena<BY_HANDLE_FILE_INFORMATION>();
      if (GetFileInformationByHandle(handle, info) == 0) return null;
      final id = info.ref;
      return '${id.dwVolumeSerialNumber}:${id.nFileIndexHigh}'
          ':${id.nFileIndexLow}';
    });
  } finally {
    CloseHandle(handle);
  }
}
