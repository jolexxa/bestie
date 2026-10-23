import 'package:app_use_case/app_use_case.dart';
import 'package:bestie/src/app/router/router.dart';
import 'package:bestie_ui/bestie_ui.dart' show AppMode;
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';
import 'package:ui_state_repository/ui_state_repository.dart';

class _MockUiStateRepository extends Mock implements UiStateRepository {}

void main() {
  group('RouterLogic', () {
    late AppUseCase app;
    late RouterLogic logic;

    setUp(() {
      app = AppUseCase(uiState: _MockUiStateRepository());
      logic = RouterLogic(app: app)..start();
    });

    tearDown(() async {
      logic.dispose();
      await app.dispose();
    });

    test('mirrors which overlay the app shows', () async {
      expect(logic.value.paletteOpen, isFalse);
      expect(logic.value.configOpen, isFalse);
      expect(logic.value.overlayOpen, isFalse);

      app.togglePalette();
      await Future<void>.delayed(Duration.zero);
      expect(logic.value.paletteOpen, isTrue);
      expect(logic.value.overlayOpen, isTrue);

      // Exclusivity lives in the use case; the router just reflects it.
      app.openConfig();
      await Future<void>.delayed(Duration.zero);
      expect(logic.value.paletteOpen, isFalse);
      expect(logic.value.configOpen, isTrue);

      app.closeConfig();
      await Future<void>.delayed(Duration.zero);
      expect(logic.value.overlayOpen, isFalse);
    });

    test('cycles and jumps the app mode', () {
      expect(logic.value.mode, AppMode.chat);

      logic.input(const NextMode());
      expect(logic.value.mode, AppMode.chat);

      logic.input(const PreviousMode());
      expect(logic.value.mode, AppMode.chat);

      logic.input(const SwitchToMode(AppMode.chat));
      expect(logic.value.mode, AppMode.chat);
    });
  });
}
