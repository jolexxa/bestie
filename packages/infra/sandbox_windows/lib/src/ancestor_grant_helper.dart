import 'dart:io' show stderr;

import 'package:file/file.dart';
import 'package:file/local.dart';

import 'package:sandbox_windows/src/win32_provisioner.dart';
import 'package:sandbox_windows/src/windows_provisioner.dart';
import 'package:win32_dart/win32_dart.dart';

/// Non-inheriting optional folder metadata.
const parentCapabilityName = 'bestie.parents';

/// The argument that turns a bestie launch into the elevated helper.
const grantSandboxAncestorsFlag = '--grant-sandbox-ancestor-attributes';

/// Grants read access to each directory’s attributes without inheritance.
class SandboxAncestorGrant {
  /// Grants through [provisioner] to [capabilitySid], complaining on [stderr].
  /// A null SID is reported as a failure.
  SandboxAncestorGrant({
    required String? capabilitySid,
    WindowsProvisioner? provisioner,
    StringSink? stderr,
    FileSystem fileSystem = const LocalFileSystem(),
    String? Function(String) identity = windowsFileIdentity,
  }) : _fs = fileSystem,
       _identity = identity,
       _provisioner = provisioner,
       _capabilitySid = capabilitySid,
       _stderr = stderr;

  final FileSystem _fs;
  final String? Function(String) _identity;
  final WindowsProvisioner? _provisioner;
  final String? _capabilitySid;
  final StringSink? _stderr;

  /// The exit code the helper ends with when every grant applied.
  static const applied = 0;

  /// The exit code the helper ends with when a grant could not be applied.
  static const failed = 2;

  /// Handles a fixed operation and verified local directories only.
  int runVerified(List<String> arguments) {
    if (arguments.length < 3 ||
        arguments.length.isEven ||
        !const {'add', 'remove'}.contains(arguments.first)) {
      return failed;
    }
    final sid = _capabilitySid;
    if (sid == null) return failed;
    final remove = arguments.first == 'remove';
    final native = _provisioner ?? Win32Provisioner();
    for (var i = 1; i < arguments.length; i += 2) {
      final path = arguments[i];
      if (!RegExp(r'^[a-zA-Z]:\\').hasMatch(path) ||
          path.substring(2).contains(':') ||
          _fs.typeSync(path, followLinks: false) !=
              FileSystemEntityType.directory ||
          _fs.directory(path).resolveSymbolicLinksSync().toLowerCase() !=
              path.toLowerCase() ||
          _identity(path) != arguments[i + 1]) {
        return failed;
      }
      final held = native.holdsCapability(
        capabilitySid: sid,
        path: path,
        rights: fileReadAttributes,
        inheritance: NO_INHERITANCE,
        exact: true,
      );
      if (held is GrantInspectionFailed) return failed;
      if (remove) {
        if (held is GrantHeld &&
            native.revokeCapability(capabilitySid: sid, path: path) != null) {
          return failed;
        }
      } else if (held is GrantMissing && run([path]) != applied) {
        return failed;
      }
    }
    return applied;
  }

  /// Grants each of [paths], reporting the exit code for the helper process.
  int run(List<String> paths) {
    final capabilitySid = _capabilitySid;
    if (capabilitySid == null) {
      (_stderr ?? stderr).writeln(
        'could not derive the bestie.parents capability',
      );
      return failed;
    }
    final provisioner = _provisioner ?? Win32Provisioner();
    for (final path in paths) {
      final reason = provisioner.grantCapability(
        capabilitySid: capabilitySid,
        path: path,
        rights: fileReadAttributes,
        inheritance: NO_INHERITANCE,
      );
      if (reason != null) {
        (_stderr ?? stderr).writeln('$path: $reason');
        return failed;
      }
    }
    return applied;
  }

  /// The optional parent capability on this host.
  static String? derivedCapabilitySid({Capabilities? capabilities}) {
    final derived = (capabilities ?? Capabilities(win32)).sidFor(
      parentCapabilityName,
    );
    if (derived is! SidSucceeded) return null;
    try {
      return derived.sid.asString();
    } finally {
      derived.sid.close();
    }
  }
}
