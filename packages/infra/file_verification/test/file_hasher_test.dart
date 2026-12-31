import 'dart:async';

import 'package:cancellation/cancellation.dart';
import 'package:file/file.dart';
import 'package:file/memory.dart';
import 'package:file_verification/file_verification.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _MockFile extends Mock implements File {}

const _correctHash =
    '5faa4eec3611556812c2d74b437c8c49add3f910f10063d801441f7d75cd5e3b';
final _payload = List<int>.generate(40, (index) => index);

void main() {
  group('FileHasher', () {
    test('digests a file', () async {
      final payloadFile = MemoryFileSystem.test().file('/payload.bin')
        ..writeAsBytesSync(_payload);

      expect(
        await const FileHasher().sha256Of(
          payloadFile,
          cancellation: CancellationToken.none,
        ),
        isA<FileHashed>().having(
          (hashed) => hashed.digest,
          'digest',
          _correctHash,
        ),
      );
    });

    test('stops reading at the next chunk once cancelled', () async {
      final cancellation = CancellationTokenSource();
      var stoppedReading = false;
      final chunks = StreamController<List<int>>(
        onCancel: () => stoppedReading = true,
      );
      final bigFile = _MockFile();
      when(bigFile.openRead).thenAnswer((_) => chunks.stream);

      final hashing = const FileHasher().sha256Of(
        bigFile,
        cancellation: cancellation.token,
      );
      chunks.add(_payload);
      await pumpEventQueue();
      cancellation.cancel();
      chunks.add(_payload);

      expect(await hashing, isA<FileHashCancelled>());
      expect(stoppedReading, isTrue);
    });
  });
}
