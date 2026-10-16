import 'package:file/memory.dart';
import 'package:files_data_source/files_data_source.dart';
import 'package:shell_repository/src/session/transcript_reader.dart';
import 'package:test/test.dart';

void main() {
  group('EmptyTranscript', () {
    test('has nothing anywhere', () async {
      final empty = EmptyTranscript('/work/out/never');

      expect(empty.path, '/work/out/never');
      expect(empty.lines, 0);
      expect(empty.chars, 0);
      expect(await empty.locate(5), RecordCursor.start);
      expect(await empty.records(0, 10), isEmpty);
    });
  });

  group('StoredTranscript', () {
    test('is read at the path of the record it holds', () async {
      final files = FilesDataSource(
        fileSystem: MemoryFileSystem.test(),
        workingDirectory: '/work',
      );
      final record = await files.openRecordFile('out/call-1');
      await record.finish();
      await record.close();
      final stored = StoredTranscript((await files.openRecords('out/call-1'))!);

      expect(stored.path, '/work/out/call-1');
      expect(stored.lines, 0);

      await stored.dispose();
    });
  });
}
