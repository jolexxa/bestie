import 'dart:io';

import 'package:intentions/intentions.dart';
import 'package:path/path.dart' as p;

@model
sealed class TargetLookup {
  const TargetLookup();
}

@model
final class TargetUnavailable extends TargetLookup {
  const TargetUnavailable(this.reason);
  final String reason;
}

enum TargetKind { file, directory }

@model
final class AccessTarget extends TargetLookup {
  const AccessTarget(
    this.source,
    this.path,
    this.anchor,
    this.identity, {
    this.kind = TargetKind.directory,
  });
  final TargetKind kind;
  final String source;
  final String path;
  final String anchor;
  final String identity;
  bool get needsCreation => path != anchor;

  bool matches(TargetLookup other) =>
      other is AccessTarget &&
      other.kind == kind &&
      other.path == path &&
      other.anchor == anchor &&
      other.identity == identity;
}

@dataSource
class SandboxTargets {
  const SandboxTargets(this._identity, {p.Context? paths}) : _paths = paths;

  final p.Context? _paths;
  p.Context get _path => _paths ?? p.context;
  bool get _windows => _path.style == p.Style.windows;

  final String? Function(String path) _identity;

  TargetLookup resolve(String source) {
    if (!_path.isAbsolute(source) || source.contains('\x00')) {
      return const TargetUnavailable('invalid absolute path');
    }
    if (_windows &&
        (!RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(source) ||
            source.substring(2).contains(':') ||
            _path
                .split(source)
                .any(
                  (part) =>
                      part != '..' &&
                      part != '.' &&
                      (part.endsWith(' ') || part.endsWith('.')),
                ))) {
      return const TargetUnavailable('ambiguous Windows path');
    }
    try {
      var candidate = source;
      final missing = <String>[];
      while (true) {
        try {
          final anchor = Directory(candidate).resolveSymbolicLinksSync();
          if (missing.isNotEmpty && !directory(anchor)) {
            return const TargetUnavailable('parent is not a directory');
          }
          final identity = _identity(anchor);
          if (identity == null) {
            return const TargetUnavailable('cannot verify target identity');
          }
          final kind = missing.isNotEmpty || directory(anchor)
              ? TargetKind.directory
              : FileSystemEntity.typeSync(anchor, followLinks: false) ==
                    FileSystemEntityType.file
              ? TargetKind.file
              : null;
          if (kind == null) {
            return const TargetUnavailable('not a regular file or directory');
          }
          return AccessTarget(
            source,
            _path.joinAll([anchor, ...missing]),
            anchor,
            identity,
            kind: kind,
          );
        } on FileSystemException catch (e) {
          final code = e.osError?.errorCode;
          final name = _path.basename(candidate);
          if ((code != 2 && !(_windows && code == 3)) ||
              FileSystemEntity.typeSync(candidate, followLinks: false) !=
                  FileSystemEntityType.notFound ||
              name == '..' ||
              name == '.' ||
              _path.dirname(candidate) == candidate) {
            return TargetUnavailable(e.message);
          }
          missing.insert(0, name);
          candidate = _path.dirname(candidate);
        }
      }
    } on Object catch (e) {
      return TargetUnavailable('cannot verify path: $e');
    }
  }

  TargetLookup approve(AccessTarget target) {
    const changed = TargetUnavailable('target changed since approval');
    if (!target.matches(resolve(target.source))) return changed;
    if (!target.needsCreation) return target;
    var parent = target.anchor;
    var identity = target.identity;
    try {
      for (final name in _path.split(
        _path.relative(target.path, from: target.anchor),
      )) {
        final next = _path.join(parent, name);
        if (Directory(parent).resolveSymbolicLinksSync() != parent ||
            _identity(parent) != identity ||
            FileSystemEntity.typeSync(next, followLinks: false) !=
                FileSystemEntityType.notFound) {
          return changed;
        }
        Directory(next).createSync();
        final created = resolve(next);
        if (created is! AccessTarget ||
            created.needsCreation ||
            created.path != next) {
          return changed;
        }
        parent = next;
        identity = created.identity;
      }
      final expected = AccessTarget(
        target.source,
        target.path,
        target.path,
        identity,
      );
      return expected.matches(resolve(target.source)) ? expected : changed;
    } on FileSystemException catch (e) {
      return TargetUnavailable('could not create directory: ${e.message}');
    }
  }

  bool directory(String path) => Directory(path).existsSync();
}
