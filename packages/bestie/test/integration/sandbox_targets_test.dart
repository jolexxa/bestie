@Tags(['integration'])
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:posix_dart/posix_dart.dart' show posixFileIdentity;
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:test/test.dart';
import 'package:win32_dart/win32_dart.dart' show windowsFileIdentity;

void main() {
  final identity = Platform.isWindows ? windowsFileIdentity : posixFileIdentity;
  final targets = SandboxTargets(identity);
  late Directory root;

  setUp(() {
    root = Directory(
      Directory.systemTemp.createTempSync('policy_').resolveSymbolicLinksSync(),
    );
  });
  tearDown(() => root.deleteSync(recursive: true));

  test('identity follows a directory through content changes and rename', () {
    final dir = root.createTempSync('café_');
    final id = identity(dir.path);
    expect(id, isNotNull);
    expect(id, isNot(identity(root.path)));
    File(p.join(dir.path, 'content')).writeAsStringSync('ok');
    expect(identity(dir.path), id);
    final moved = dir.renameSync('${dir.path}_renamed');
    expect(identity(dir.path), isNull);
    expect(identity(moved.path), id);
  });

  test('an unavailable identity prevents approval', () {
    final request = targets.resolve(root.path) as AccessTarget;
    final unavailable = SandboxTargets((_) => null);
    expect(unavailable.resolve(root.path), isA<TargetUnavailable>());
    expect(unavailable.approve(request), isA<TargetUnavailable>());
  });

  test('only explicit approval creates a missing directory chain', () {
    final path = p.join(root.path, 'one', 'two');
    final ask = targets.resolve(path) as AccessTarget;
    expect(ask.anchor, root.path);
    expect(ask.needsCreation, isTrue);
    expect(targets.directory(path), isFalse);
    final created = targets.approve(ask) as AccessTarget;
    expect(created.path, path);
    expect(created.needsCreation, isFalse);
    expect(targets.directory(path), isTrue);
    expect(targets.approve(ask), isA<TargetUnavailable>());
    expect(targets.approve(created), same(created));
  });

  test('replacing a directory with the same name invalidates its identity', () {
    final original = root.createTempSync();
    final ask = targets.resolve(original.path) as AccessTarget;
    original.renameSync('${original.path}-old');
    Directory(original.path).createSync();
    expect(targets.approve(ask), isA<TargetUnavailable>());
  });

  test('a file can be identified but cannot parent a requested folder', () {
    final file = File(p.join(root.path, 'plain'))..createSync();
    final target = targets.resolve(file.path) as AccessTarget;
    expect(target.identity, identity(file.path));
    expect(target.needsCreation, isFalse);
    expect(
      targets.resolve(p.join(file.path, 'child')),
      isA<TargetUnavailable>(),
    );
  });

  test('relative and malformed paths are rejected', () {
    for (final path in ['relative', '\x00']) {
      expect(targets.resolve(path), isA<TargetUnavailable>());
    }
  });

  if (!Platform.isWindows) {
    test(
      'resolves symlinks before parent traversal and rejects substitutions',
      () {
        final outside = root.createTempSync();
        final inner = outside.createTempSync();
        final alias = Link(p.join(root.path, 'alias'))..createSync(inner.path);
        final ask = targets.resolve('${alias.path}/../cache') as AccessTarget;
        expect(ask.path, p.join(outside.path, 'cache'));
        alias.updateSync(root.path);
        expect(targets.approve(ask), isA<TargetUnavailable>());
        expect(Directory(ask.path).existsSync(), isFalse);
        alias.updateSync(p.join(root.path, 'missing'));
        expect(targets.resolve(alias.path), isA<TargetUnavailable>());
      },
    );
  }
}
