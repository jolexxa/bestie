import 'dart:async';

import 'package:app_use_case/app_use_case.dart';
import 'package:bestie_chat_view/src/workspace/state/shell_workspace_data.dart';
import 'package:bestie_chat_view/src/workspace/state/shell_workspace_input.dart';
import 'package:bestie_chat_view/src/workspace/state/shell_workspace_output.dart';
import 'package:bestie_chat_view/src/workspace/state/shell_workspace_state.dart';
import 'package:bestie_shell_use_case/bestie_shell_use_case.dart';
import 'package:intentions/intentions.dart';
import 'package:logic_bloc_adapter/logic_bloc_adapter.dart';
import 'package:logic_blocks/logic_blocks.dart';
import 'package:shell_repository/shell_repository.dart';

// ── Logic block ───────────────────────────────────────

@PartOf(ShellWorkspaceCubit)
final class ShellWorkspaceLogic extends LogicBlock<ShellWorkspaceState> {
  ShellWorkspaceLogic({
    required ShellUseCase shell,
    required AppUseCase app,
    required bool split,
  }) {
    final remembered = app.uiState;
    set(
      ShellWorkspaceData(
        split: split,
        open: split && (remembered.workspaceOpen ?? true),
        splitFraction: remembered.workspaceFraction,
      )..shells = shell.userShells,
    );
    set(shell);
    set(app);
    set(ChatFocusedState());
    set(WorkspaceFocusedState());
    set(TerminalOverChatState());
    set(TerminalOverWorkspaceState());
  }

  StreamSubscription<List<ShellSessionSummary>>? _rosterSub;
  StreamSubscription<void>? _toggleSub;

  @override
  Transition getInitialState() => to<ChatFocusedState>();

  @override
  void onStart() {
    final shell = get<ShellUseCase>();
    get<ShellWorkspaceData>().shells = shell.userShells;
    _rosterSub = shell.userShellsStream.listen(
      (shells) => input(RosterUpdated(shells)),
    );
    _toggleSub = get<AppUseCase>().workspaceToggles.listen(
      (_) => input(const ToggleOpen()),
    );
  }

  @override
  void onStop() {
    unawaited(_rosterSub?.cancel());
    _rosterSub = null;
    unawaited(_toggleSub?.cancel());
    _toggleSub = null;
  }
}

/// View model for the shell workspace tab host.
@viewModel
class ShellWorkspaceCubit extends LogicBloc<ShellWorkspaceState> {
  ShellWorkspaceCubit({required ShellWorkspaceLogic logic}) : super(logic) {
    binding.onOutput<StateUpdated>((_) => emit(state));
  }

  /// Shows the tab registered under [id].
  void select(String id) => input(SelectTab(id));

  /// Adopts the pinned tabs the current selection can show, in strip order.
  void syncPinnedTabs(List<String> pinnedIds) =>
      input(PinnedTabsSynced(pinnedIds));

  /// Brings the pinned area forward on its sticky tab, past any shell tab.
  void showPinnedArea() => input(const PinnedAreaShown());

  /// Opens a user shell sized to the content area and shows it.
  void openShell() => input(const OpenShell());

  /// Reports the cell size the content area was laid out at.
  void paneSized({required int rows, required int cols}) =>
      input(PaneSized(rows: rows, cols: cols));

  /// Brings the workspace on screen, or takes it off.
  void toggleOpen() => input(const ToggleOpen());

  /// Gives the workspace the default for the side of the split breakpoint the
  /// screen is now on.
  void splitSizeChanged({required bool split}) =>
      input(SplitSizeChanged(split: split));

  /// Follows the split's handle as it is dragged.
  void splitDragged(double fraction) => input(SplitDragged(fraction));

  /// Lets the split's handle go.
  void splitDragEnded() => input(const SplitDragEnded());

  /// Steps to the next tab along the strip, wrapping.
  void nextTab() => input(const NextTab());

  /// Steps [delta] views along Chat and the pinned tabs, wrapping.
  void cycleView(int delta) => input(CycleView(delta));

  /// Closes the tab registered under [id], tearing down its shell.
  void closeTab(ShellSessionId id) => input(CloseTab(id));

  /// Closes the shell on screen, if one is.
  void closeShownShell() => input(const CloseShownShell());

  /// Routes a raw left press to the pane it landed in.
  void clickedAt(ClickRegion region) => input(ClickedAt(region));

  /// Moves the keys between the chat and the workspace.
  void toggleFocus() => input(const ToggleFocus());

  /// Hands the keys back to the chat.
  void focusChat() => input(const FocusChat());

  /// Toggles the shown shell's keyboard.
  void toggleTerminalInput() => input(const ToggleTerminalInput());
}
