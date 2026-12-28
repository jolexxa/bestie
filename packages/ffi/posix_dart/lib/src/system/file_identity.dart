import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:posix_dart/src/bindings/linux_stat.dart' as linux;
import 'package:posix_dart/src/bindings/macos_stat.dart' as macos;

/// Identifies a file or directory by device and inode.
String? posixFileIdentity(String path) => using((arena) {
  final name = path.toNativeUtf8(allocator: arena).cast<Char>();
  if (Platform.isMacOS) {
    final info = arena<macos.Stat>();
    if (macos.stat(name, info) != 0) return null;
    return '${info.ref.st_dev}:${info.ref.st_ino}';
  }
  if (!Platform.isLinux) return null;
  final info = arena<linux.Stat>();
  if (linux.stat(name, info) != 0) return null;
  return '${info.ref.st_dev}:${info.ref.st_ino}';
});
