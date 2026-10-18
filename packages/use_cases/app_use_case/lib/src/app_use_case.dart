import 'dart:async';

import 'package:command_protocol/command_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:rxdart/rxdart.dart';

/// What covers the app: nothing, the command palette, or the config screen.
/// The two overlays never show together.
@model
enum AppOverlay { none, palette, config }

/// App-wide state and operations.
@useCase
class AppUseCase implements CommandContribution {
  AppUseCase() {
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

  final _overlay = BehaviorSubject<AppOverlay>.seeded(AppOverlay.none);

  final _workspaceToggles = StreamController<void>.broadcast();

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
  }
}
