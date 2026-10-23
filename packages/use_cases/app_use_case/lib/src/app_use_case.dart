import 'dart:async';

import 'package:command_protocol/command_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:rxdart/rxdart.dart';
import 'package:ui_state_repository/ui_state_repository.dart';

/// What covers the app: nothing, the command palette, or the config screen.
/// The two overlays never show together.
@model
enum AppOverlay { none, palette, config }

/// Where the chat screen's keys go: the chat, the workspace beside it, or a
/// shell's terminal.
@model
enum KeyFocus { chat, workspace, terminal }

/// App-wide state and operations.
@useCase
class AppUseCase implements CommandContribution {
  AppUseCase({required UiStateRepository uiState}) : _uiState = uiState {
    commands = List.unmodifiable([
      Command(
        id: 'nav.openConfig',
        title: 'Open configuration',
        glyph: '⚙',
        shortcut: 'Ctrl+O',
        description: 'Edit providers, API keys, and the theme',
        tier: CommandTier.primary,
        group: 'App',
        availability: alwaysAvailable(),
        body: CommandFlow(invoke: _openConfigInvoke),
      ),
      Command(
        id: 'nav.toggleWorkspace',
        title: 'Toggle workspace',
        glyph: '◨',
        shortcut: 'Ctrl+D',
        description: 'Show or hide the inspector and terminals beside the chat',
        group: 'App',
        availability: alwaysAvailable(),
        body: CommandFlow(invoke: _toggleWorkspaceInvoke),
      ),
    ]);
  }

  @override
  late final List<Command> commands;

  final UiStateRepository _uiState;

  /// What the app remembers about its own layout.
  UiState get uiState => _uiState.current;

  /// Keeps the chat's share of a split screen for the next run.
  void rememberWorkspaceSplit(double fraction) =>
      _uiState.rememberWorkspaceFraction(fraction);

  /// Keeps whether the workspace is beside the chat for the next run.
  void rememberWorkspaceOpen({required bool open}) =>
      _uiState.rememberWorkspaceOpen(open: open);

  final _overlay = BehaviorSubject<AppOverlay>.seeded(AppOverlay.none);

  final _workspaceToggles = StreamController<void>.broadcast();

  final _keyFocus = BehaviorSubject<KeyFocus>.seeded(KeyFocus.chat);

  /// Where the chat screen's keys go, now and as it changes.
  ValueStream<KeyFocus> get keyFocusStream => _keyFocus.stream;

  /// Reports that the chat screen's keys moved to [focus].
  void focus(KeyFocus focus) {
    if (_keyFocus.value == focus) return;
    _keyFocus.add(focus);
  }

  /// Each time something asks for the workspace to be shown or hidden.
  Stream<void> get workspaceToggles => _workspaceToggles.stream;

  void toggleWorkspace() => _workspaceToggles.add(null);

  /// The overlay covering the app right now.
  AppOverlay get overlay => _overlay.value;

  /// The overlay covering the app, now and as it changes.
  ValueStream<AppOverlay> get overlayStream => _overlay.stream;

  void toggleConfig() => _toggle(AppOverlay.config);

  void openConfig() => _show(AppOverlay.config);

  void closeConfig() => _hide(AppOverlay.config);

  void togglePalette() => _toggle(AppOverlay.palette);

  void openPalette() => _show(AppOverlay.palette);

  void closePalette() => _hide(AppOverlay.palette);

  void _toggle(AppOverlay which) =>
      overlay == which ? _hide(which) : _show(which);

  void _show(AppOverlay which) {
    if (overlay == which) return;
    _overlay.add(which);
  }

  void _hide(AppOverlay which) {
    if (overlay != which) return;
    _overlay.add(AppOverlay.none);
  }

  Future<CommandResult> _openConfigInvoke(Answers answers) async {
    openConfig();
    return const CommandRan();
  }

  Future<CommandResult> _toggleWorkspaceInvoke(Answers answers) async {
    toggleWorkspace();
    return const CommandRan();
  }

  Future<void> dispose() async {
    await _overlay.close();
    await _workspaceToggles.close();
    await _keyFocus.close();
  }
}
