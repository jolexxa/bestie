import 'package:bestie_ui/bestie_ui.dart';
import 'package:test/test.dart';

RouterContext _context({required bool overlayOpen}) => RouterContext(
  mode: AppMode.chat,
  overlayOpen: overlayOpen,
  switchToMode: (_) {},
  toggleConfig: () {},
);

void main() {
  group('RouterContext', () {
    test('gives focus to the active page while no overlay is open', () {
      expect(_context(overlayOpen: false).focusFor(AppMode.chat), isTrue);
    });

    test('keeps focus from every page while an overlay is open', () {
      expect(_context(overlayOpen: true).focusFor(AppMode.chat), isFalse);
    });
  });
}
