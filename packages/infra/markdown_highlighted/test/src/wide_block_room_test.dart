import 'package:markdown_highlighted/markdown_highlighted.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

void main() {
  group('WideBlockRoom', () {
    test('tells its dependents only when the bleed changes', () {
      const room = WideBlockRoom(bleed: 4, child: SizedBox());
      expect(
        room.updateShouldNotify(
          const WideBlockRoom(bleed: 4, child: SizedBox()),
        ),
        isFalse,
      );
      expect(
        room.updateShouldNotify(
          const WideBlockRoom(bleed: 2, child: SizedBox()),
        ),
        isTrue,
      );
    });
  });
}
