import 'dart:async';

import 'package:agents_use_case/agents_use_case.dart';
import 'package:app_use_case/app_use_case.dart';
import 'package:bestie/src/app/status_bar/state/status_bar_cubit.dart';
import 'package:bestie/src/app/status_bar/state/status_bar_logic.dart';
import 'package:bestie/src/app/status_bar/state/status_bar_output.dart';
import 'package:bestie_chat_view/bestie_chat_view.dart' show KeyFocusHints;
import 'package:bestie_config_view/bestie_config_view.dart' show configHintsFor;
import 'package:bestie_palette_view/bestie_palette_view.dart'
    show paletteHintsFor;
import 'package:bestie_ui/bestie_ui.dart';
import 'package:blocterm/blocterm.dart';
import 'package:commands_use_case/commands_use_case.dart';
import 'package:config_use_case/config_use_case.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';
import 'package:provider_repository/provider_repository.dart';
import 'package:provider_use_case/provider_use_case.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';

/// The status bar across the bottom of the app.
@view
class StatusBarComponent extends StatelessComponent {
  const StatusBarComponent({required this.rows, super.key});

  /// One row, or two with the hints above the balance and meter.
  final int rows;

  @override
  Component build(BuildContext context) {
    final providers = RepositoryProvider.of<ProviderUseCase>(context);
    final chat = RepositoryProvider.of<AgentsUseCase>(context);
    final sandboxes = RepositoryProvider.of<SandboxUseCase>(context);
    final app = RepositoryProvider.of<AppUseCase>(context);
    final config = RepositoryProvider.of<ConfigUseCase>(context);
    final commands = RepositoryProvider.of<CommandsUseCase>(context);
    return BlocProvider<StatusBarCubit>.create(
      create: (_) => StatusBarCubit(
        providers: providers,
        chat: chat,
        sandboxes: sandboxes,
        app: app,
        config: config,
        commands: commands,
      ),
      child: _StatusBarBand(rows: rows),
    );
  }
}

/// Renders the bar from the cubit's state and acts on the signals a rebuild
/// cannot carry.
@view
class _StatusBarBand extends StatefulComponent {
  const _StatusBarBand({required this.rows});

  final int rows;

  @override
  State<_StatusBarBand> createState() => _StatusBarBandState();
}

class _StatusBarBandState extends State<_StatusBarBand> {
  StreamSubscription<SandboxBecameReady>? _readySub;
  StreamSubscription<SandboxForgotGrants>? _forgotSub;

  @override
  void initState() {
    super.initState();
    final cubit = BlocProvider.of<StatusBarCubit>(context, listen: false);
    _readySub = cubit.outputsOf<SandboxBecameReady>().listen(
      (output) => _onSandboxReady(output.notice),
    );
    _forgotSub = cubit.outputsOf<SandboxForgotGrants>().listen(
      (output) => _onGrantsForgotten(output.forgotten),
    );
  }

  @override
  void dispose() {
    unawaited(_readySub?.cancel());
    _readySub = null;
    unawaited(_forgotSub?.cancel());
    _forgotSub = null;
    super.dispose();
  }

  void _onSandboxReady(String? notice) {
    if (!mounted) return;
    BannerNotifier.of(context).show(
      BannerNotification(
        message: notice ?? 'Sandbox ready',
        icon: notice == null ? '✓' : '⛨',
        style: notice == null ? BannerStyle.success : BannerStyle.info,
      ),
    );
  }

  void _onGrantsForgotten(GrantsForgotten event) {
    if (!mounted) return;
    BannerNotifier.of(context).show(
      BannerNotification(
        message: grantsForgottenReading(event.paths.length, mode: event.mode),
        icon: '⛨',
        style: BannerStyle.info,
      ),
    );
  }

  @override
  Component build(BuildContext context) {
    return BlocBuilder<StatusBarCubit, StatusBarState>(
      builder: (context, state) => StatusBar(
        rows: component.rows,
        leading: switch (state.overlay) {
          AppOverlay.none => modelReading(
            state.status,
            effortLevel: state.effortLevel,
            effortKey: AgentsUseCase.reasoningEffortShortcut,
          ),
          AppOverlay.config => HintReading(
            configHintsFor(editing: state.configEditing),
          ),
          AppOverlay.palette => HintReading(
            paletteHintsFor(state.commandSession),
          ),
        },
        focusHint: state.tabFocus?.tabHint,
        remaining: state.remaining,
        reading: contextReadingOf(state.stats),
      ),
    );
  }
}

/// The model answering by its short name once it is up, else the configured
/// id, with the [effortLevel] it is set to and the [effortKey] that steps it.
ModelReading modelReading(
  ProviderStatus status, {
  String? effortLevel,
  String? effortKey,
}) => ModelReading(
  model: switch (status) {
    ProviderStatusUnconfigured() => '',
    ProviderStatusConnecting(:final model) ||
    ProviderStatusFailed(:final model) => model.modelId,
    ProviderStatusReady(:final model) => model.name,
  },
  effortLevel: effortLevel,
  effortKey: effortKey,
);

/// The context meter's reading of [stats], or null before there are any.
ContextReading? contextReadingOf(ChatContextStats? stats) => switch (stats) {
  null => null,
  final stats => ContextReading(
    used: stats.cachedTokens,
    total: stats.contextSize,
    remainingPercent: stats.remainingPercent,
  ),
};

String grantsForgottenReading(int count, {AccessMode mode = AccessMode.write}) {
  if (mode == AccessMode.read) {
    return switch (count) {
      0 => 'No read grants to forget',
      1 => 'Forgot 1 read grant',
      _ => 'Forgot $count read grants',
    };
  }
  return switch (count) {
    0 => 'No granted write directories to forget',
    1 => 'Forgot 1 granted write directory',
    _ => 'Forgot $count granted write directories',
  };
}
