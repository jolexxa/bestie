import 'package:intentions/intentions.dart';
import 'package:shell_repository/shell_repository.dart';

/// Inputs to the shell workspace logic block.
@model
sealed class ShellWorkspaceInput {
  const ShellWorkspaceInput();
}

/// The use case published a new roster of open user shells.
@model
final class RosterUpdated extends ShellWorkspaceInput {
  const RosterUpdated(this.shells);

  final List<ShellSessionSummary> shells;
}

/// The user picked the tab registered under [id].
@model
final class SelectTab extends ShellWorkspaceInput {
  const SelectTab(this.id);

  final String id;
}

/// The selection changed, so the set of pinned tabs it can show did too. The
/// pinned-tab analog of [RosterUpdated].
@model
final class PinnedTabsSynced extends ShellWorkspaceInput {
  const PinnedTabsSynced(this.pinnedIds);

  final List<String> pinnedIds;
}

/// The user picked a row to read, so the pinned area comes forward — even when
/// a shell tab was covering it — on whichever pinned tab is sticky.
@model
final class PinnedAreaShown extends ShellWorkspaceInput {
  const PinnedAreaShown();
}

/// The user asked for a new shell sized to the content area.
@model
final class OpenShell extends ShellWorkspaceInput {
  const OpenShell();
}

/// The content area was laid out at a new cell size.
@model
final class PaneSized extends ShellWorkspaceInput {
  const PaneSized({required this.rows, required this.cols});

  final int rows;
  final int cols;
}

/// The user asked for the workspace to come on screen, or to leave it.
@model
final class ToggleOpen extends ShellWorkspaceInput {
  const ToggleOpen();
}

/// The screen crossed the split breakpoint: [split] when the workspace now
/// fits beside the chat.
@model
final class SplitSizeChanged extends ShellWorkspaceInput {
  const SplitSizeChanged({required this.split});

  final bool split;
}

/// The split's handle is being dragged: the chat now takes [fraction] of the
/// width.
@model
final class SplitDragged extends ShellWorkspaceInput {
  const SplitDragged(this.fraction);

  final double fraction;
}

/// The split's handle was let go.
@model
final class SplitDragEnded extends ShellWorkspaceInput {
  const SplitDragEnded();
}

/// The user stepped to the next tab along the strip, pinned tabs then
/// shells, wrapping at the end.
@model
final class NextTab extends ShellWorkspaceInput {
  const NextTab();
}

/// The user stepped [delta] views along Chat, then each pinned tab, wrapping
/// at either end. Chat is the workspace closed.
@model
final class CycleView extends ShellWorkspaceInput {
  const CycleView(this.delta);

  final int delta;
}

/// The user closed the tab registered under [id].
@model
final class CloseTab extends ShellWorkspaceInput {
  const CloseTab(this.id);

  final ShellSessionId id;
}

/// The user closed the shell on screen, if one is.
@model
final class CloseShownShell extends ShellWorkspaceInput {
  const CloseShownShell();
}

/// Where a raw left press landed, as the page attributes it from what the
/// mouse was over.
@model
enum ClickRegion { chat, workspace, terminal, elsewhere }

/// A raw left press landed in [region].
@model
final class ClickedAt extends ShellWorkspaceInput {
  const ClickedAt(this.region);

  final ClickRegion region;
}

/// The user moved the keys to the other pane: from the chat into the
/// workspace on its shown tab, or from the workspace back to the chat.
@model
final class ToggleFocus extends ShellWorkspaceInput {
  const ToggleFocus();
}

/// The user handed the keys back to the chat; below the split that also
/// takes the workspace off screen.
@model
final class FocusChat extends ShellWorkspaceInput {
  const FocusChat();
}

/// The user toggled the shown shell's keyboard: a terminal that has the keys
/// hands them back to the pane that had them, otherwise the shell takes them.
@model
final class ToggleTerminalInput extends ShellWorkspaceInput {
  const ToggleTerminalInput();
}
