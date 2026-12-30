import 'dart:io';

import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:test/test.dart';

class _Directory extends Mock implements Directory {}

void main() {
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
