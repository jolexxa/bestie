import 'package:bestie_config_view/src/state/config_input.dart';
import 'package:bestie_config_view/src/state/config_logic.dart';
import 'package:bestie_config_view/src/state/config_output.dart';
import 'package:bestie_config_view/src/state/provider_config_input.dart';
import 'package:bestie_config_view/src/state/provider_config_logic.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:config_repository/config_repository.dart';
import 'package:config_use_case/config_use_case.dart';
import 'package:fireworks_use_case/fireworks_use_case.dart';
import 'package:intentions/intentions.dart';
import 'package:logic_bloc_adapter/logic_bloc_adapter.dart';
import 'package:openrouter_use_case/openrouter_use_case.dart';
import 'package:provider_use_case/provider_use_case.dart';

/// View-model for the config overlay.
@viewModel
class ConfigCubit extends LogicBloc<ConfigState> {
  ConfigCubit({
    required this.configUseCase,
    required this.layout,
    required ProviderUseCase providers,
    required OpenRouterConfigKeys openRouter,
    required FireworksConfigKeys fireworks,
    required int toolCount,
    this.onCommandRequested,
  }) : super(
         ConfigLogic(
           configUseCase: configUseCase,
           layout: layout,
           providers: ProviderConfigLogic(
             providers: providers,
             config: configUseCase,
             openRouter: openRouter,
             fireworks: fireworks,
           ),
         ),
       ) {
    binding
      ..onOutput<ConfigStateUpdated>((_) => emit(state))
      ..onOutput<CloseRequested>((_) => onCloseRequested?.call())
      ..onOutput<CursorMoved>((output) => onCursorMoved?.call(output.index))
      ..onOutput<PageChanged>((_) => onPageChanged?.call())
      ..onOutput<ConfigCommandRequested>(_openCommand);
    input(Initialize(toolCount: toolCount));
  }

  final ConfigUseCase configUseCase;

  /// The fully-built layout for this overlay, injected from bootstrap.
  final ConfigLayout layout;

  void Function()? onCloseRequested;
  final CommandOpenResult Function(CommandOpenRequest request)?
  onCommandRequested;

  void _openCommand(ConfigCommandRequested output) {
    final result = onCommandRequested?.call(output.request);
    if (result case CommandOpenRejected(:final reason)) {
      input(
        ProviderCommandRejected(reason ?? 'The model picker could not open'),
      );
    }
  }

  /// Called when the row selection moves. The view scrolls to keep the
  /// selected row visible.
  void Function(int index)? onCursorMoved;

  /// Called when the selected page changes. The view resets its scroll
  /// position to the top.
  void Function()? onPageChanged;

  /// The resolver for reading/writing config values.
  ConfigView get resolver => configUseCase;
  ProviderConfigState get providerState => state.providerState;

  // ── Input forwarders ────────────────────────────────────

  void moveSelection(int delta) => input(MoveSelection(delta));
  void changePage(int delta) => input(ChangePage(delta));
  void adjustValue(int delta) => input(InlineAdjust(delta));
  void beginEdit() => input(const BeginEdit());
  void resetParam() => input(const ResetParam());
  void confirmEdit(String text) => input(ConfirmEdit(text));
  void cancelEdit() => input(const CancelEdit());
  void activateProvider() => input(const ProviderActivate());
  void selectProviderRow(int index) => input(SelectRow(index));
  void requestClose() => input(const RequestClose());

  /// Called by the hosting view when the config sheet becomes visible.
  void openSession({required int toolCount}) =>
      input(OpenSession(toolCount: toolCount));

  /// Called by the hosting view when the config sheet becomes hidden.
  void closeSession() => input(const CloseSession());
}
