import 'package:intentions/intentions.dart';
import 'package:shell_repository/shell_repository.dart';

/// Id of the pinned Details tab — a selected item's output.
const detailsTabId = 'details';

/// Id of the pinned `{ }` tab — a selected item's inputs.
const propertiesTabId = 'properties';

/// Shared mutable data stored on the logic block blackboard.
@model
class ShellWorkspaceData {
  ShellWorkspaceData({
    required this.split,
    required this.open,
    required this.splitFraction,
  });

  /// Whether the screen is wide enough for the workspace beside the chat.
  bool split;

  /// Whether the workspace is on screen: beside the chat at split sizes,
  /// in place of it below them.
  bool open;

  /// The chat's share of a split screen once the handle has been dragged, or
  /// null for the chat-first default.
  double? splitFraction;

  /// Rows the content area was last laid out at, so a new shell spawns at
  /// the size it will be shown at rather than reflowing on first paint.
  int paneRows = 24;

  /// Columns the content area was last laid out at.
  int paneCols = 80;

  /// The open user shells, one tab each.
  List<ShellSessionSummary> shells = const [];

  /// The shell tab currently shown, or null when a pinned tab is.
  ShellSessionId? activeShellId;

  /// The pinned tabs visible for the current selection, in strip order.
  List<String> pinnedIds = const [detailsTabId];

  /// The pinned tab shown when no shell is.
  String activePinnedId = detailsTabId;

  /// Whether the last press only handed the chat its keys back.
  bool pressFocusedChat = false;
}
