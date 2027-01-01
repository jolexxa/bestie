import 'dart:async';

import 'package:agents_use_case/agents_use_case.dart';
import 'package:app_use_case/app_use_case.dart';
import 'package:bestie/src/app/status_bar/state/status_bar_cubit.dart';
import 'package:bestie/src/app/status_bar/state/status_bar_data.dart';
import 'package:bestie/src/app/status_bar/state/status_bar_input.dart';
import 'package:bestie/src/app/status_bar/state/status_bar_output.dart';
import 'package:commands_use_case/commands_use_case.dart';
import 'package:config_use_case/config_use_case.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:logic_blocks/logic_blocks.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:provider_repository/provider_repository.dart';
import 'package:provider_use_case/provider_use_case.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';

@PartOf(StatusBarCubit)
final class StatusBarLogic extends LogicBlock<StatusBarState> {
  StatusBarLogic({
    required ProviderUseCase providers,
    required AgentsUseCase chat,
    required SandboxUseCase sandboxes,
    required AppUseCase app,
    required ConfigUseCase config,
    required CommandsUseCase commands,
  }) : _providers = providers,
       _chat = chat,
       _sandboxes = sandboxes,
       _app = app,
       _config = config,
       _commands = commands {
    set(
      StatusBarData(
        status: const ProviderStatusUnconfigured(),
        credits: providers.lastCredits,
        sandbox: const SandboxReady(),
        overlay: app.overlay,
        keyFocus: app.keyFocusStream.value,
        configEditing: config.editingAddress,
        commandSession: commands.session,
      ),
    );
    set(WatchingState());
  }

  final ProviderUseCase _providers;
  final AgentsUseCase _chat;
  final SandboxUseCase _sandboxes;
  final AppUseCase _app;
  final ConfigUseCase _config;
  final CommandsUseCase _commands;
  final List<StreamSubscription<void>> _subs = [];

  @override
  void onStart() {
    _subs
      ..add(
        _providers.statusStream.listen(
          (status) => input(ProviderStatusChanged(status)),
        ),
      )
      ..add(
        _providers.creditsStream.listen(
          (credits) => input(CreditsChanged(credits)),
        ),
      )
      ..add(
        _chat.conversationStream
            .map((state) => state.conversationPhase)
            .distinct()
            .listen((phase) => input(ConversationChanged(phase))),
      )
      ..add(
        _chat.viewedStats.listen((stats) => input(ContextStatsChanged(stats))),
      )
      ..add(
        _chat.reasoningMode.listen((mode) => input(ReasoningModeChanged(mode))),
      )
      ..add(
        _sandboxes.readiness.listen(
          (readiness) => input(SandboxReadinessChanged(readiness)),
        ),
      )
      ..add(
        _sandboxes.pendingApproval.listen(
          (request) => input(ApprovalAskChanged(asked: request != null)),
        ),
      )
      ..add(
        _sandboxes.grantsForgotten.listen(
          (forgotten) => input(GrantsForgottenReported(forgotten)),
        ),
      )
      ..add(
        _app.overlayStream.listen(
          (overlay) => input(OverlayVisibilityChanged(overlay)),
        ),
      )
      ..add(
        _app.keyFocusStream.listen((focus) => input(KeyFocusChanged(focus))),
      )
      ..add(
        _config.editingStream.listen(
          (address) => input(ConfigEditingChanged(address)),
        ),
      )
      ..add(
        _commands.sessionStream.listen(
          (session) => input(CommandSessionChanged(session)),
        ),
      );
  }

  @override
  void onStop() {
    for (final sub in _subs) {
      unawaited(sub.cancel());
    }
    _subs.clear();
  }

  @override
  Transition getInitialState() => to<WatchingState>();
}

// ── States ────────────────────────────────────────────────

@model
sealed class StatusBarState extends StateLogic<StatusBarState> {
  StatusBarData get data => get<StatusBarData>();

  /// Where the provider connection stands.
  ProviderStatus get status => data.status;

  /// The last balance heard from the provider, if any.
  CreditsResult? get credits => data.credits;

  /// How far along the session's sandbox is since startup.
  SandboxReadiness get sandbox => data.sandbox;

  /// Money left on the account, when the provider keeps a balance.
  double? get remaining => switch (data.credits) {
    CreditsFetched(:final credits) => credits.remaining,
    _ => null,
  };

  /// The effort level, when the model offers more than one.
  String? get effortLevel => switch (data.status) {
    ProviderStatusReady(:final reasoningModes) when reasoningModes.length > 1 =>
      data.reasoningMode,
    _ => null,
  };

  /// The viewed conversation's context fill, once it has one.
  ChatContextStats? get stats => data.stats;

  /// The overlay covering the app, if any.
  AppOverlay get overlay => data.overlay;

  /// Where the chat screen's keys go.
  KeyFocus get keyFocus => data.keyFocus;

  /// Where Tab moves the keys from, or null while an overlay or an ask for
  /// write access has Tab.
  KeyFocus? get tabFocus =>
      data.overlay == AppOverlay.none && !data.approvalPending
      ? data.keyFocus
      : null;

  /// Whether a config value is being typed.
  bool get configEditing => data.configEditing != null;

  /// Where the command session stands.
  CommandSession get commandSession => data.commandSession;
}

@model
final class WatchingState extends StatusBarState {
  WatchingState() {
    on<ProviderStatusChanged>((input) {
      final cameUp =
          input.status is ProviderStatusReady &&
          data.status is! ProviderStatusReady;
      data.status = input.status;
      if (cameUp) output(const RefreshCreditsRequested());
      output(const StatusBarStateUpdated());
      return toSelf();
    });
    on<CreditsChanged>((input) {
      data.credits = input.credits;
      output(const StatusBarStateUpdated());
      return toSelf();
    });
    on<ConversationChanged>((input) {
      final settled =
          data.turnInFlight && input.conversation == ConversationPhase.idle;
      data.turnInFlight = input.conversation == ConversationPhase.turnInFlight;
      if (settled) output(const RefreshCreditsRequested());
      return toSelf();
    });
    on<ContextStatsChanged>((input) {
      if (input.stats != data.stats) {
        data.stats = input.stats;
        output(const StatusBarStateUpdated());
      }
      return toSelf();
    });
    on<ReasoningModeChanged>((input) {
      if (data.reasoningMode == input.mode) return toSelf();
      data.reasoningMode = input.mode;
      output(const StatusBarStateUpdated());
      return toSelf();
    });
    on<OverlayVisibilityChanged>((input) {
      if (input.overlay == data.overlay) return toSelf();
      data.overlay = input.overlay;
      output(const StatusBarStateUpdated());
      return toSelf();
    });
    on<KeyFocusChanged>((input) {
      if (input.focus == data.keyFocus) return toSelf();
      data.keyFocus = input.focus;
      output(const StatusBarStateUpdated());
      return toSelf();
    });
    on<ApprovalAskChanged>((input) {
      if (input.asked == data.approvalPending) return toSelf();
      data.approvalPending = input.asked;
      output(const StatusBarStateUpdated());
      return toSelf();
    });
    on<ConfigEditingChanged>((input) {
      if (input.address == data.configEditing) return toSelf();
      data.configEditing = input.address;
      output(const StatusBarStateUpdated());
      return toSelf();
    });
    on<CommandSessionChanged>((input) {
      final moved =
          input.session.runtimeType != data.commandSession.runtimeType ||
          input.session.topPaneId != data.commandSession.topPaneId;
      data.commandSession = input.session;
      if (moved) output(const StatusBarStateUpdated());
      return toSelf();
    });
    on<SandboxReadinessChanged>((input) {
      final cameUp =
          input.readiness is SandboxReady && data.sandbox is! SandboxReady;
      data.sandbox = input.readiness;
      if (input.readiness case SandboxReady(:final notice)) {
        if (cameUp || notice != null) output(SandboxBecameReady(notice));
      }
      output(const StatusBarStateUpdated());
      return toSelf();
    });
    on<GrantsForgottenReported>((input) {
      output(SandboxForgotGrants(input.forgotten));
      return toSelf();
    });
  }
}

extension on CommandSession {
  /// The visible pane's id; null when no pane is up.
  int? get topPaneId => switch (this) {
    CommandSessionPane(:final visible) => visible.id,
    _ => null,
  };
}
