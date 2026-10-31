import 'dart:async';

import 'package:agents_use_case/agents_use_case.dart';
import 'package:app_use_case/app_use_case.dart';
import 'package:bestie/src/app/status_bar/state/status_bar_input.dart';
import 'package:bestie/src/app/status_bar/state/status_bar_logic.dart';
import 'package:bestie/src/app/status_bar/state/status_bar_output.dart';
import 'package:commands_use_case/commands_use_case.dart';
import 'package:config_use_case/config_use_case.dart';
import 'package:intentions/intentions.dart';
import 'package:logic_bloc_adapter/logic_bloc_adapter.dart';
import 'package:provider_use_case/provider_use_case.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';

/// View model for the status bar.
@viewModel
class StatusBarCubit extends LogicBloc<StatusBarState> {
  StatusBarCubit({
    required ProviderUseCase providers,
    required AgentsUseCase chat,
    required SandboxUseCase sandboxes,
    required AppUseCase app,
    required ConfigUseCase config,
    required CommandsUseCase commands,
  }) : _providers = providers,
       super(
         StatusBarLogic(
           providers: providers,
           chat: chat,
           sandboxes: sandboxes,
           app: app,
           config: config,
           commands: commands,
         ),
       ) {
    binding
      ..onOutput<StatusBarStateUpdated>((_) => emit(state))
      ..onOutput<RefreshCreditsRequested>(
        (_) => unawaited(_providers.refreshCredits()),
      );
    input(SandboxReadinessChanged(sandboxes.readiness.value));
    input(ProviderStatusChanged(providers.status));
  }

  final ProviderUseCase _providers;
}
