import 'package:bestie_chat_view/src/view/details/change_text.dart';
import 'package:bestie_chat_view/src/view/details/item_details.dart';
import 'package:test/test.dart';

void main() {
  test('sums a new file up as its path and line count', () {
    expect(
      createdSummary(
        const CreatedFileSection(
          callId: 'tc1',
          path: 'lib/new.dart',
          lines: 2,
          chars: 4,
        ),
      ),
      'lib/new.dart  +2',
    );
  });

  test('sums a change up as its path and line counts', () {
    expect(
      diffSummary(
        const DiffSection(
          callId: 'tc1',
          path: 'lib/a.dart',
          lines: 40,
          added: 12,
          removed: 3,
        ),
      ),
      'lib/a.dart  +12 −3',
    );
  });
}
