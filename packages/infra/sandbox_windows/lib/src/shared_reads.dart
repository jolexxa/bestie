import 'package:file/file.dart';

/// A directory that leads to a protected path must never pass its grant
/// down to children, even when the protected path does not exist yet.
class SharedReadTarget {
  /// Named object and whether descendants inherit the permission.
  const SharedReadTarget(this.path, {required this.recursive});

  /// Existing object in the shared policy.
  final String path;

  /// Whether the entire tree is free of protected paths.
  final bool recursive;
}

/// Partitions a broad read without changing permissions on secret objects.
Iterable<SharedReadTarget> sharedReads(
  FileSystem fs,
  List<String> roots,
  List<String> holes,
) sync* {
  final paths = fs.path;
  final seen = <String>{};
  bool covers(String a, String b) => paths.equals(a, b) || paths.isWithin(a, b);
  Iterable<SharedReadTarget> visit(String path) sync* {
    if (!seen.add(paths.normalize(path).toLowerCase()) ||
        holes.any((h) => covers(h, path))) {
      return;
    }
    final type = fs.typeSync(path, followLinks: false);
    if (type == FileSystemEntityType.file) {
      yield SharedReadTarget(path, recursive: false);
      return;
    }
    if (type != FileSystemEntityType.directory) return;
    final split = holes.any((h) => covers(path, h));
    yield SharedReadTarget(path, recursive: !split);
    if (!split) return;
    for (final child in fs.directory(path).listSync(followLinks: false)) {
      yield* visit(child.path);
    }
  }

  for (final root in roots) {
    yield* visit(root);
  }
}
