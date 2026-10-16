import 'package:file/memory.dart';
import 'package:shell_history_store/shell_history_store.dart';
import 'package:shell_repository/src/session/shell_history_reader.dart';
import 'package:test/test.dart';

void main() {
  group('ShellEmptyHistory', () {
    test('has nothing anywhere', () async {
      final empty = ShellEmptyHistory('/work/out/never');

      expect(empty.path, '/work/out/never');
      expect(empty.lines, 0);
      expect(empty.chars, 0);
      expect(await empty.locate(5), RecordCursor.start);
      expect(await empty.records(0, 10), isEmpty);
    });
  });

  group('ShellStoredHistory', () {
    test('is read at the path of the record it holds', () async {
      final file = MemoryFileSystem.test().file('/work/out/call-1')
        ..createSync(recursive: true);
      final record = await RecordFile.create(file);
      await record.close();
      final stored = ShellStoredHistory(await RecordFile.open(file));

      expect(stored.path, '/work/out/call-1');
      expect(stored.lines, 0);

      await stored.dispose();
    });
  });
}
