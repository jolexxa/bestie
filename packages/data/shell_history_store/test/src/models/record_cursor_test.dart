import 'package:shell_history_store/shell_history_store.dart';
import 'package:test/test.dart';

void main() {
  test('the start of a recording is its first record, not into it', () {
    expect(RecordCursor.start.record, 0);
    expect(RecordCursor.start.into, 0);
  });

  test('reads as where it points', () {
    expect(const RecordCursor(3, 4).toString(), 'RecordCursor(3, 4)');
  });
}
