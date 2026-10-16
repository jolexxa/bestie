import 'dart:async';

import 'package:bestie_chat_view/src/view/details/state/shell_call_data.dart';
import 'package:bestie_chat_view/src/view/details/state/shell_call_input.dart';
import 'package:bestie_chat_view/src/view/details/state/shell_call_output.dart';
import 'package:bestie_chat_view/src/view/details/state/shell_call_state.dart';
import 'package:bestie_shell_use_case/bestie_shell_use_case.dart';
import 'package:intentions/intentions.dart';
import 'package:logic_bloc_adapter/logic_bloc_adapter.dart';
import 'package:logic_blocks/logic_blocks.dart';

// ── Logic block ───────────────────────────────────────

@PartOf(ShellCallCubit)
final class ShellCallLogic extends LogicBlock<ShellCallState> {
  ShellCallLogic({
    required ShellUseCase shell,
    required String toolCallId,
    required String agentId,
  }) {
    set(ShellCallData(toolCallId: toolCallId, agentId: agentId));
    set(shell);
    set(ShellCallEmpty());
    set(ShellCallPending());
    set(ShellCallAttached());
  }

  StreamSubscription<ShellCallAttachment>? _attachments;

  /// Opens holding nothing — the first attachment arrives a microtask later,
  /// before any frame, so a call with something to show is never seen empty.
  @override
  Transition getInitialState() => to<ShellCallEmpty>();

  @override
  void onStart() {
    final data = get<ShellCallData>();
    _attachments = get<ShellUseCase>()
        .watchShell(data.toolCallId, agentId: data.agentId)
        .listen((attachment) => input(AttachmentPublished(attachment)));
  }

  /// Stops following. The use case owns every surface it published, so
  /// nothing here is released.
  @override
  void onStop() {
    unawaited(_attachments?.cancel());
    _attachments = null;
  }
}

/// View model for what a tool call has to show of its shell.
@viewModel
class ShellCallCubit extends LogicBloc<ShellCallState> {
  ShellCallCubit({required ShellCallLogic logic}) : super(logic) {
    binding.onOutput<AttachmentChanged>((_) => emit(state));
  }
}
