import 'dart:io';

import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:test/test.dart';

class _Directory extends Mock implements Directory {}

void main() {
  test('Windows refuses ambiguous paths before looking up any identity', () {
    final targets = SandboxTargets(
      (_) => fail('unexpected lookup'),
      paths: p.windows,
    );
    for (final path in [
      r'\\server\file',
      r'C:\file:ads',
      r'C:\dir.\file',
      r'C:\dir \file',
    ]) {
      expect(targets.resolve(path), isA<TargetUnavailable>());
    }
  });

  test('a regular file is an exact read target', () {
    final path = p.absolute('one');
    final file = _Directory();
    when(file.resolveSymbolicLinksSync).thenReturn(path);
    when(file.existsSync).thenReturn(false);
    final targets = SandboxTargets((_) => 'id');
    IOOverrides.runZoned(
      () {
        final found = targets.resolve(path) as AccessTarget;
        expect(found.kind, TargetKind.file);
        expect(targets.approve(found), same(found));
        expect(
          SandboxTargets((_) => throw StateError('lost')).resolve(path),
          isA<TargetUnavailable>(),
        );
      },
      createDirectory: (_) => file,
      fseGetTypeSync: (_, _) => FileSystemEntityType.file,
    );
  });

  test('permission denied never means a missing directory', () {
    final denied = _Directory();
    when(
      denied.resolveSymbolicLinksSync,
    ).thenThrow(const FileSystemException('denied', '', OSError('denied', 5)));
    IOOverrides.runZoned(() {
      expect(
        SandboxTargets((_) => 'id').resolve(p.absolute('private')),
        isA<TargetUnavailable>(),
      );
      verifyNever(denied.createSync);
    }, createDirectory: (_) => denied);
  });

  for (final scenario in ['approved', 'permission denied', 'parent replaced']) {
    test('creation validates each new folder and its anchor: $scenario', () {
      final anchor = p.absolute('parent');
      final parent = _Directory();
      final child = _Directory();
      final path = p.join(anchor, 'new');
      var created = false;
      var id = 'initial';
      when(parent.resolveSymbolicLinksSync).thenReturn(anchor);
      when(parent.existsSync).thenReturn(true);
      when(child.resolveSymbolicLinksSync).thenAnswer((_) {
        if (created) return path;
        throw const FileSystemException('missing', '', OSError('missing', 2));
      });
      when(child.existsSync).thenAnswer((_) => created);
      when(child.createSync).thenAnswer((_) {
        if (scenario == 'permission denied') {
          throw const FileSystemException('denied');
        }
        created = true;
      });
      final targets = SandboxTargets(
        (value) => value == anchor ? id : 'created',
      );
      IOOverrides.runZoned(
        () {
          final request = targets.resolve(path) as AccessTarget;
          expect(created, isFalse);
          if (scenario == 'parent replaced') id = 'replaced';
          final result = targets.approve(request);
          if (scenario == 'approved') {
            expect((result as AccessTarget).identity, 'created');
            expect(result.needsCreation, isFalse);
            expect(targets.approve(request), isA<TargetUnavailable>());
          } else {
            expect(result, isA<TargetUnavailable>());
            expect(created, isFalse);
          }
        },
        createDirectory: (value) => value == anchor ? parent : child,
        fseGetTypeSync: (_, _) => FileSystemEntityType.notFound,
      );
    });
  }

  test('only a directory can anchor a missing child', () {
    final anchor = p.absolute('parent');
    final child = p.join(anchor, 'cache');
    final missing = _Directory();
    final parent = _Directory();
    when(missing.resolveSymbolicLinksSync).thenThrow(
      const FileSystemException('missing', '', OSError('not found', 2)),
    );
    when(parent.resolveSymbolicLinksSync).thenReturn(anchor);
    final targets = SandboxTargets((path) => 'identity');

    IOOverrides.runZoned(
      () {
        when(parent.existsSync).thenReturn(false);
        expect(targets.resolve(child), isA<TargetUnavailable>());
        when(parent.existsSync).thenReturn(true);
        final request = targets.resolve(child) as AccessTarget;
        expect(request.anchor, anchor);
        expect(request.path, child);
        expect(request.needsCreation, isTrue);
      },
      createDirectory: (path) => path == anchor ? parent : missing,
      fseGetTypeSync: (_, _) => FileSystemEntityType.notFound,
    );
  });
}
