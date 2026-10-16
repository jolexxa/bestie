import 'dart:async';

import 'package:bestie_chat_view/src/view/details/state/tool_record_cubit.dart';
import 'package:bestie_chat_view/src/view/details/state/tool_record_state.dart';
import 'package:bestie_tools_use_case/bestie_tools_use_case.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/legacy.dart';
import 'package:blocterm/blocterm.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// The text record a tool call left on disk, drawn through [render] once it
/// is read back, with a line saying so while it is on its way.
@view
class ToolRecordView extends StatefulComponent {
  const ToolRecordView({
    required this.toolCallId,
    required this.agentId,
    required this.render,
    super.key,
  });

  /// The call whose record to follow.
  final String toolCallId;

  /// The agent that made the call.
  final String agentId;

  /// Draws the record's text once it is in memory.
  final Component Function(String text) render;

  @override
  State<ToolRecordView> createState() => _ToolRecordViewState();
}

class _ToolRecordViewState extends State<ToolRecordView> {
  late final ToolRecordCubit _cubit = ToolRecordCubit(
    logic: ToolRecordLogic(
      tools: RepositoryProvider.of<ToolsUseCase>(context),
      toolCallId: component.toolCallId,
      agentId: component.agentId,
    ),
  );

  @override
  void dispose() {
    unawaited(_cubit.close());
    super.dispose();
  }

  @override
  Component build(BuildContext context) =>
      BlocBuilder<ToolRecordCubit, ToolRecordState>(
        bloc: _cubit,
        builder: (context, state) => switch (state) {
          ToolRecordEmpty() => Text(
            'no record on disk',
            style: TextStyle(color: AppTheme.of(context).muted),
          ),
          ToolRecordPending(:final bytes) => Text(
            'reading ${bytes.asByteSize} from disk',
            style: TextStyle(color: AppTheme.of(context).muted),
          ),
          ToolRecordAttached(:final text) => component.render(text),
        },
      );
}
