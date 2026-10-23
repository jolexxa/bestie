import 'package:bestie_ui/bestie_ui.dart';
import 'package:test/test.dart';

/// The invariants that keep a retune from breaking a breakpoint, and the
/// derived values the design doc states.
void main() {
  group('invariants', () {
    test("the split's minimums fit at M", () {
      expect(
        chatMin + handleWidth + workspaceMin,
        lessThanOrEqualTo(WidthClass.m.minColumns),
      );
    });

    test('Regular keeps a readable timeline at its first row count', () {
      expect(
        chromeRows(HeightClass.regular) + timelineMin,
        lessThanOrEqualTo(HeightClass.regular.minRows),
      );
    });

    test('Short keeps a readable timeline at the smallest S', () {
      expect(
        chromeRows(HeightClass.short) + timelineMin,
        lessThanOrEqualTo(referenceS.height),
      );
    });
  });

  group('derived values', () {
    test('chat is the measure with padding either side', () {
      expect(chatMin, 64);
    });

    test('a user shell gets a classic 80-column terminal', () {
      expect(workspaceIdeal, 89);
    });

    test('the workspace is chat-first', () {
      expect(workspaceWidth(referenceM.width.toInt()), 55);
      expect(workspaceWidth(referenceL.width.toInt()), 83);
      expect(workspaceWidth(referenceXl.width.toInt()), 89);
    });

    test('Regular chrome is the rows the doc counts', () {
      expect(chromeRows(HeightClass.regular), 21);
    });
  });

  group('inspector tokens', () {
    test('a thread card previews three properties and windows eight rows', () {
      expect(previewRows, 3);
      expect(threadWindowRows, 8);
    });

    test("an agent's shell keeps a classic 24 rows", () {
      expect(agentShellRows, 24);
    });

    test('the tab groups sit a word apart', () {
      expect(tabGroupGap, 3);
    });
  });

  group('per-class tokens', () {
    test('side padding grows with the class', () {
      expect(WidthClass.xs.sidePadding, 2);
      expect(WidthClass.s.sidePadding, 3);
      expect(WidthClass.m.sidePadding, 4);
    });

    test('cards pad two columns only at M', () {
      expect(WidthClass.xs.cardPaddingColumns, 1);
      expect(WidthClass.s.cardPaddingColumns, 1);
      expect(WidthClass.m.cardPaddingColumns, 2);
    });

    test('Short halves the input and the trays', () {
      expect(HeightClass.short.inputRows, 3);
      expect(HeightClass.regular.inputRows, 6);
      expect(HeightClass.short.zoneRows, 2);
      expect(HeightClass.regular.zoneRows, 4);
    });
  });
}
