import 'dart:async';

import 'package:bestie_chat_view/src/view/details/state/shell_call_cubit.dart';
import 'package:bestie_chat_view/src/view/details/state/shell_call_state.dart';
import 'package:bestie_chat_view/src/workspace/shell_pane.dart';
import 'package:bestie_shell_use_case/bestie_shell_use_case.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/legacy.dart';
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
  });

  /// The call whose shell to follow.
  final String toolCallId;

  /// The agent that made the call.
  final String agentId;

  /// Drawn instead when the call ran no shell and left no record of one.
  final Component? fallback;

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
            color: AppTheme.of(context).background,
            child: Text(
              'reading ${bytes.asByteSize} from disk',
              style: TextStyle(color: AppTheme.of(context).muted),
            ),
          ),
          ShellCallAttached(:final surface, :final replay) => Column(
            children: [
              if (replay != null && replay.clipped)
                Text(
                  'earlier output on disk · ${replay.totalChars.withCommas} '
                  'chars',
                  style: TextStyle(color: AppTheme.of(context).muted),
                ),
              Expanded(
                child: ShellPane(
                  key: ValueKey(surface),
                  surface: surface,
                  interactive: false,
                ),
              ),
            ],
          ),
        },
      );
}
