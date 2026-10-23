import 'package:app_use_case/app_use_case.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';
import 'package:ui_state_repository/ui_state_repository.dart';

class _MockUiStateRepository extends Mock implements UiStateRepository {}

extension on Command {
  CommandFlow get flow => body as CommandFlow;
}

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  late _MockUiStateRepository uiState;
  late AppUseCase useCase;

  setUp(() {
    uiState = _MockUiStateRepository();
    useCase = AppUseCase(uiState: uiState);
  });

  tearDown(() => useCase.dispose());

  group('overlay', () {
    test('starts with nothing over the app, and replays it', () async {
      expect(useCase.overlay, AppOverlay.none);
      final seen = <AppOverlay>[];
      useCase.overlayStream.listen(seen.add);
      await _settle();
      expect(seen, [AppOverlay.none]);
    });

    test('toggleConfig shows and hides config', () async {
      final seen = <AppOverlay>[];
      useCase.overlayStream.listen(seen.add);

      useCase.toggleConfig();
      expect(useCase.overlay, AppOverlay.config);

      useCase.toggleConfig();
      expect(useCase.overlay, AppOverlay.none);

      await _settle();
      expect(seen, [AppOverlay.none, AppOverlay.config, AppOverlay.none]);
    });

    test('togglePalette shows and hides the palette', () {
      useCase.togglePalette();
      expect(useCase.overlay, AppOverlay.palette);

      useCase.togglePalette();
      expect(useCase.overlay, AppOverlay.none);
    });

    test('opening one overlay replaces the other', () async {
      final seen = <AppOverlay>[];
      useCase.overlayStream.listen(seen.add);

      useCase
        ..openPalette()
        ..openConfig()
        ..openPalette();

      await _settle();
      expect(seen, [
        AppOverlay.none,
        AppOverlay.palette,
        AppOverlay.config,
        AppOverlay.palette,
      ]);
    });

    test('closing an overlay that is not up changes nothing', () async {
      final seen = <AppOverlay>[];
      useCase
        ..openPalette()
        ..overlayStream.listen(seen.add)
        ..closeConfig()
        ..closePalette()
        ..closePalette();

      await _settle();
      expect(seen, [AppOverlay.palette, AppOverlay.none]);
    });

    test('showing the overlay already up emits nothing', () async {
      final seen = <AppOverlay>[];
      useCase
        ..openConfig()
        ..overlayStream.listen(seen.add)
        ..openConfig();

      await _settle();
      expect(seen, [AppOverlay.config]);
    });
  });

  group('nav.openConfig command', () {
    test('is contributed', () {
      expect(useCase.commands.map((c) => c.id), contains('nav.openConfig'));
    });

    test('is always available', () async {
      final command = useCase.commands.firstWhere(
        (c) => c.id == 'nav.openConfig',
      );
      final gates = <Availability>[];
      final sub = command.availability.listen(gates.add);
      addTearDown(sub.cancel);
      await _settle();
      expect(gates.first, isA<Available>());
    });

    test('opens the config overlay when invoked', () async {
      final command = useCase.commands.firstWhere(
        (c) => c.id == 'nav.openConfig',
      );
      expect(
        await command.flow.invoke(const Answers.empty()),
        isA<CommandRan>(),
      );
      expect(useCase.overlay, AppOverlay.config);
    });
  });

  group('nav.toggleWorkspace command', () {
    Command command() =>
        useCase.commands.firstWhere((c) => c.id == 'nav.toggleWorkspace');

    test('names its key', () {
      expect(command().shortcut, 'Ctrl+D');
    });

    test('is always available', () async {
      final gates = <Availability>[];
      final sub = command().availability.listen(gates.add);
      addTearDown(sub.cancel);
      await _settle();
      expect(gates.first, isA<Available>());
    });

    test('asks for the workspace once when invoked', () async {
      final toggles = <void>[];
      final sub = useCase.workspaceToggles.listen(toggles.add);
      addTearDown(sub.cancel);

      expect(
        await command().flow.invoke(const Answers.empty()),
        isA<CommandRan>(),
      );
      await _settle();
      expect(toggles, hasLength(1));
    });
  });

  group('remembered layout', () {
    test('reads what the repository remembers', () {
      when(
        () => uiState.current,
      ).thenReturn(const UiState(workspaceFraction: 0.6));
      expect(useCase.uiState.workspaceFraction, 0.6);
    });

    test('remembers the split through the repository', () {
      useCase.rememberWorkspaceSplit(0.55);
      verify(() => uiState.rememberWorkspaceFraction(0.55)).called(1);
    });

    test('remembers the open state through the repository', () {
      useCase.rememberWorkspaceOpen(open: false);
      verify(() => uiState.rememberWorkspaceOpen(open: false)).called(1);
    });
  });

  group('keyFocus', () {
    test('starts in the chat and replays where the keys went', () async {
      final seen = <KeyFocus>[];
      useCase.keyFocusStream.listen(seen.add);
      useCase
        ..focus(KeyFocus.workspace)
        ..focus(KeyFocus.workspace)
        ..focus(KeyFocus.terminal);
      await _settle();
      expect(seen, [KeyFocus.chat, KeyFocus.workspace, KeyFocus.terminal]);
      expect(useCase.keyFocusStream.value, KeyFocus.terminal);
    });
  });

  test('dispose ends the workspace requests', () async {
    final disposed = AppUseCase(uiState: uiState);
    final done = disposed.workspaceToggles.isEmpty;
    await disposed.dispose();
    expect(await done, isTrue);
  });
}
