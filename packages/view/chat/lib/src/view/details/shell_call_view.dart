import 'dart:async';

import 'package:bestie_chat_view/src/view/details/state/shell_call_cubit.dart';
import 'package:bestie_chat_view/src/view/details/state/shell_call_state.dart';
import 'package:bestie_chat_view/src/workspace/shell_pane.dart';
import 'package:bestie_shell_use_case/bestie_shell_use_case.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:blocterm/blocterm.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// The shell a tool call ran in, drawn on the same read-only terminal the user
/// watches agent shells through and filling the space it is given.
@view
class ShellCallView extends StatefulComponent {
  const ShellCallView({
    required this.toolCallId,
    required this.agentId,
    this.fallback,
    super.key,
  }) : windowRows = null;

  /// The last [rows] of the shell, for a card that previews it.
  const ShellCallView.window({
    required this.toolCallId,
    required this.agentId,
    required int rows,
    super.key,
  }) : windowRows = rows,
       fallback = null;

  /// The call whose shell to follow.
  final String toolCallId;

  /// The agent that made the call.
  final String agentId;

  /// Drawn instead when the call ran no shell and left no record of one.
  final Component? fallback;

  /// Rows a window shows, or null to fill the space given.
  final int? windowRows;

  @override
  State<ShellCallView> createState() => _ShellCallViewState();
}

class _ShellCallViewState extends State<ShellCallView> {
  late final ShellCallCubit _cubit = ShellCallCubit(
    logic: ShellCallLogic(
      shell: RepositoryProvider.of<ShellUseCase>(context),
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
      BlocBuilder<ShellCallCubit, ShellCallState>(
        bloc: _cubit,
        builder: (context, state) => switch (state) {
          ShellCallEmpty() => component.fallback ?? const SizedBox.shrink(),
          ShellCallPending(:final bytes) => Container(
            color: AppTheme.of(context).surfaceBase,
            child: Text(
              'reading ${bytes.asByteSize} from disk',
              style: TextStyle(color: AppTheme.of(context).textMuted),
            ),
          ),
          ShellCallAttached(:final surface, :final replay) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: component.windowRows == null
                ? MainAxisSize.max
                : MainAxisSize.min,
            children: [
              if (replay != null && replay.clipped)
                Text(
                  'earlier output on disk · ${replay.totalChars.withCommas} '
                  'chars',
                  style: TextStyle(color: AppTheme.of(context).textMuted),
                ),
              switch (component.windowRows) {
                final rows? => ShellPane.window(
                  key: ValueKey(surface),
                  surface: surface,
                  rows: rows,
                ),
                null => Expanded(
                  child: ShellPane(
                    key: ValueKey(surface),
                    surface: surface,
                    interactive: false,
                  ),
                ),
              },
            ],
          ),
        },
      );
}
