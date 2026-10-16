import 'dart:async';

import 'package:bestie_chat_view/src/view/details/state/tool_record_data.dart';
import 'package:bestie_chat_view/src/view/details/state/tool_record_input.dart';
import 'package:bestie_chat_view/src/view/details/state/tool_record_output.dart';
import 'package:bestie_chat_view/src/view/details/state/tool_record_state.dart';
import 'package:bestie_tools_use_case/bestie_tools_use_case.dart';
import 'package:intentions/intentions.dart';
import 'package:logic_bloc_adapter/logic_bloc_adapter.dart';
import 'package:logic_blocks/logic_blocks.dart';

// ── Logic block ───────────────────────────────────────

@PartOf(ToolRecordCubit)
final class ToolRecordLogic extends LogicBlock<ToolRecordState> {
  ToolRecordLogic({
    required ToolsUseCase tools,
    required String toolCallId,
    required String agentId,
  }) {
    set(ToolRecordData(toolCallId: toolCallId, agentId: agentId));
    set(tools);
    set(ToolRecordEmpty());
    set(ToolRecordPending());
    set(ToolRecordAttached());
  }

  StreamSubscription<ToolRecordAttachment>? _attachments;

  /// Opens holding nothing — the first attachment arrives a microtask later,
  /// before any frame, so a call with something to show is never seen empty.
  @override
  Transition getInitialState() => to<ToolRecordEmpty>();

  @override
  void onStart() {
    final data = get<ToolRecordData>();
    _attachments = get<ToolsUseCase>()
        .watchRecord(data.toolCallId, agentId: data.agentId)
        .listen((attachment) => input(RecordPublished(attachment)));
  }

  @override
  void onStop() {
    unawaited(_attachments?.cancel());
    _attachments = null;
  }
}

/// View model for what a tool call has to show of the text record it left.
@viewModel
class ToolRecordCubit extends LogicBloc<ToolRecordState> {
  ToolRecordCubit({required ToolRecordLogic logic}) : super(logic) {
    binding.onOutput<RecordChanged>((_) => emit(state));
  }
}
