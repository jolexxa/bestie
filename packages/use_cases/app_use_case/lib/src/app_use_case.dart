import 'dart:async';

import 'package:command_protocol/command_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:rxdart/rxdart.dart';

/// What covers the app: nothing, the command palette, or the config screen.
/// The two overlays never show together.
@model
enum AppOverlay { none, palette, config }

/// Owns which overlay covers bestie.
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
    ]);
  }

  @override
  late final List<Command> commands;

  final _overlay = BehaviorSubject<AppOverlay>.seeded(AppOverlay.none);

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

  Future<void> dispose() => _overlay.close();
}
