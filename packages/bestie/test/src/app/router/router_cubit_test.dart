import 'package:app_use_case/app_use_case.dart';
import 'package:bestie/src/app/router/router.dart';
import 'package:bestie_ui/bestie_ui.dart' show AppMode;
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';
import 'package:ui_state_repository/ui_state_repository.dart';

class _MockUiStateRepository extends Mock implements UiStateRepository {}

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  group('RouterCubit', () {
    late AppUseCase app;
    late RouterCubit cubit;

    setUp(() {
      app = AppUseCase(uiState: _MockUiStateRepository());
      cubit = RouterCubit(app: app);
    });

    tearDown(() async {
      await cubit.close();
      await app.dispose();
    });

    test('toggles the overlays through the app and mirrors them', () async {
      cubit.toggleConfig();
      await _settle();
      expect(app.overlay, AppOverlay.config);
      expect(cubit.state.configOpen, isTrue);

      cubit.togglePalette();
      await _settle();
      expect(app.overlay, AppOverlay.palette);
      expect(cubit.state.paletteOpen, isTrue);
      expect(cubit.state.configOpen, isFalse);

      cubit.togglePalette();
      await _settle();
      expect(cubit.state.overlayOpen, isFalse);
    });

    test('cycles and jumps the mode', () {
      cubit
        ..nextMode()
        ..previousMode()
        ..switchToMode(AppMode.chat);
      expect(cubit.state.mode, AppMode.chat);
    });
  });
}
