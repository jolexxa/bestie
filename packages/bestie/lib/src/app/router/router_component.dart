import 'dart:async';

import 'package:app_terminal_environment_use_case/app_terminal_environment_use_case.dart';
import 'package:app_use_case/app_use_case.dart';
import 'package:bestie/src/app/router/router.dart';
import 'package:bestie/src/app/router/voice_call_bar.dart';
import 'package:bestie/src/app/status_bar/status_bar.dart';
import 'package:bestie/src/common/theme_effects/theme_effects_scope.dart';
import 'package:bestie_chat_view/bestie_chat_view.dart';
import 'package:bestie_config_view/bestie_config_view.dart';
import 'package:bestie_palette_view/bestie_palette_view.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:blocterm/blocterm.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:commands_use_case/commands_use_case.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// Routes between primary app modes and hosts the config and palette
/// overlays, with the status bar across the bottom under all of them.
///
/// All modes remain mounted in a [Stack] so state is preserved across
/// toggles. Only the active mode receives keyboard focus. An open overlay
/// renders on top, blocking input to modes below.
@view
class Router extends StatefulComponent {
  const Router({super.key});

  /// Returns the [RouterCubit] from the nearest ancestor.
  static RouterCubit of(BuildContext context) =>
      BlocProvider.of<RouterCubit>(context, listen: false);

  @override
  State<Router> createState() => _RouterState();
}

class _RouterState extends State<Router> {
  final BannerNotifier _bannerNotifier = BannerNotifier();

  @override
  void dispose() {
    unawaited(_bannerNotifier.dispose());
    super.dispose();
  }

  static const Map<AppMode, Component> _views = {
    AppMode.chat: ChatPageView(key: ValueKey(AppMode.chat)),
  };

  List<Component> _orderedViews(AppMode mode) {
    return [
      for (final entry in _views.entries)
        if (entry.key != mode) entry.value,
      _views[mode]!,
    ];
  }

  @override
  Component build(BuildContext context) {
    final app = RepositoryProvider.of<AppUseCase>(context);
    final commands = RepositoryProvider.of<CommandsUseCase>(context);
    final environment = RepositoryProvider.of<AppTerminalEnvironmentUseCase>(
      context,
    );
    return Provider<BannerNotifier>(
      value: _bannerNotifier,
      child: BlocProvider<RouterCubit>.create(
        create: (_) => RouterCubit(app: app),
        child: Builder(
          builder: (routerContext) {
            final routerCubit = BlocProvider.of<RouterCubit>(
              routerContext,
              listen: false,
            );
            return ConfigComponent(
              overlayChanges: app.overlayStream,
              onCloseRequested: app.closeConfig,
              onSaveFailed: app.openConfig,
              onCommandRequested: (request) {
                final result = commands.openRequest(request);
                if (result is CommandOpened) app.openPalette();
                return result;
              },
              child: PaletteComponent(
                overlayChanges: app.overlayStream,
                onCloseRequested: app.closePalette,
                child: BlocBuilder<RouterCubit, RouterState>(
                  builder: (context, state) {
                    return Provider<RouterContext>(
                      value: RouterContext(
                        mode: state.mode,
                        overlayOpen: state.overlayOpen,
                        switchToMode: routerCubit.switchToMode,
                        toggleConfig: routerCubit.toggleConfig,
                      ),
                      child: Builder(
                        builder: (ctx) {
                          return InputActions(
                            actions: [
                              KeyAction(
                                label: 'Quit',
                                key: LogicalKey.keyC,
                                ctrl: true,
                                index: 1000,
                                onActivate: environment.quit,
                              ),
                              KeyAction(
                                label: 'Config',
                                key: LogicalKey.keyO,
                                ctrl: true,
                                index: 900,
                                onActivate: () => Router.of(ctx).toggleConfig(),
                              ),
                              KeyAction(
                                label: 'Palette',
                                key: LogicalKey.keyP,
                                ctrl: true,
                                index: 850,
                                onActivate: () =>
                                    Router.of(ctx).togglePalette(),
                              ),
                            ],
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  child: VoiceCallScope(
                                    child: _buildScreen(ctx, state, app),
                                  ),
                                ),
                                if (ThemeEffectsScope.of(ctx)) ...[
                                  Positioned.fill(
                                    key: const ValueKey('matrix-overlay-slot'),
                                    child: const MatrixOverlay(),
                                  ),
                                  Positioned.fill(
                                    key: const ValueKey('snow-overlay-slot'),
                                    child: const SnowOverlay(),
                                  ),
                                  Positioned.fill(
                                    key: const ValueKey('wind-overlay-slot'),
                                    child: const WindOverlay(),
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
                    );
                  },
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// The modes under the overlays, over the status bar.
  Component _buildScreen(
    BuildContext context,
    RouterState state,
    AppUseCase app,
  ) => Container(
    color: AppTheme.of(context).surfaceBase,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final rows = constraints.maxHeight.toInt();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                children: [
                  ..._orderedViews(state.mode),
                  FullScreenModal(
                    open: state.configOpen,
                    onDismiss: app.closeConfig,
                    child: const ConfigPageView(),
                  ),
                  FullScreenModal(
                    open: state.paletteOpen,
                    onDismiss: app.closePalette,
                    child: Padding(
                      padding: EdgeInsets.only(top: paletteInset.toDouble()),
                      child: const PalettePageView(),
                    ),
                  ),
                  Positioned.fill(
                    child: const Padding(
                      padding: EdgeInsets.only(top: 3, right: 2),
                      child: Align(
                        alignment: Alignment.topRight,
                        child: BannerOverlay(),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (_statusBarRows(context, screenRows: rows) case final rows?)
              StatusBarComponent(rows: rows),
          ],
        );
      },
    ),
  );

  /// The status bar's rows from the screen's drop order.okay
  int? _statusBarRows(BuildContext context, {required int screenRows}) =>
      screenRowsOrder(
        SizeClass.of(context),
        statusBar: true,
      ).fit(screenRows).extentOf(ScreenPart.statusBar);
}
