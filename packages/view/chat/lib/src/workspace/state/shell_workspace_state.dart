import 'dart:async';

import 'package:app_use_case/app_use_case.dart';
import 'package:bestie_chat_view/src/workspace/state/shell_workspace_data.dart';
import 'package:bestie_chat_view/src/workspace/state/shell_workspace_input.dart';
import 'package:bestie_chat_view/src/workspace/state/shell_workspace_output.dart';
import 'package:bestie_shell_use_case/bestie_shell_use_case.dart';
import 'package:intentions/intentions.dart';
import 'package:logic_blocks/logic_blocks.dart';
import 'package:shell_repository/shell_repository.dart';

/// Who has the keys: the chat, the workspace, or a shell's terminal over
/// one of them. The shown tab is data; the state is the focus.
@model
sealed class ShellWorkspaceState extends StateLogic<ShellWorkspaceState> {
  ShellWorkspaceState() {
    on<RosterUpdated>(_onRosterUpdated);
    on<SelectTab>(_onSelectTab);
    on<PinnedTabsSynced>(_onPinnedTabsSynced);
    on<PinnedAreaShown>(_onPinnedAreaShown);
    on<OpenShell>(_onOpenShell);
    on<PaneSized>(_onPaneSized);
    on<ToggleOpen>(_onToggleOpen);
    on<SplitSizeChanged>(_onSplitSizeChanged);
    on<SplitDragged>(_onSplitDragged);
    on<SplitDragEnded>(_onSplitDragEnded);
    on<NextTab>(_onNextTab);
    on<CycleView>(_onCycleView);
    on<CloseTab>(_onCloseTab);
    on<CloseShownShell>(_onCloseShownShell);
    on<ClickedAt>(_onClickedAt);
    on<ToggleFocus>(_onToggleFocus);
    on<FocusChat>(_onFocusChat);
    on<ToggleTerminalInput>(_onToggleTerminalInput);
  }

  ShellWorkspaceData get data => get<ShellWorkspaceData>();
  ShellUseCase get shell => get<ShellUseCase>();
  AppUseCase get app => get<AppUseCase>();

  /// The open user shells, one tab each.
  List<ShellSessionSummary> get shells => data.shells;

  /// The pinned tabs visible for the current selection, in strip order.
  List<String> get pinnedIds => data.pinnedIds;

  /// The id of the tab currently shown.
  String get activeId => data.activeShellId ?? data.activePinnedId;

  /// Whether the workspace is on screen.
  bool get open => data.open;

  /// Whether the last press only handed the chat its keys back, so the
  /// click it starts picks nothing.
  bool get pressFocusedChat => data.pressFocusedChat;

  /// Whether the screen is wide enough for the workspace beside the chat.
  bool get split => data.split;

  /// The chat's share of a split screen, or null for the chat-first default.
  double? get splitFraction => data.splitFraction;

  /// Rows the content area was last laid out at.
  int get paneRows => data.paneRows;

  /// Columns the content area was last laid out at.
  int get paneCols => data.paneCols;

  /// Every tab in strip order: the pinned tabs, then the shells.
  List<String> get tabIds => [
    ...data.pinnedIds,
    for (final summary in data.shells) summary.id,
  ];

  /// The pinned tab to fall back to when the sticky one cannot be shown.
  String get _preferredPinnedId {
    if (data.pinnedIds.contains(detailsTabId)) return detailsTabId;
    return data.pinnedIds.isEmpty ? detailsTabId : data.pinnedIds.first;
  }

  static bool _sameIds(List<String> first, List<String> second) {
    if (first.length != second.length) return false;
    for (var index = 0; index < first.length; index++) {
      if (first[index] != second[index]) return false;
    }
    return true;
  }

  /// The roster entry for the shown shell tab, or null on a pinned tab.
  ShellSessionSummary? get activeShell {
    for (final summary in data.shells) {
      if (summary.id == data.activeShellId) return summary;
    }
    return null;
  }

  /// The live session behind the shown shell tab, or null on a pinned tab
  /// or when the session has already been closed underneath us.
  ShellSession? get activeSession {
    final summary = activeShell;
    return summary == null ? null : shell.sessionFor(summary.id);
  }

  /// Whether the chat is the pane with the keys, a terminal over it or not.
  bool get chatFocused => false;

  /// Whether the workspace is the pane with the keys, a terminal over it or
  /// not.
  bool get workspaceFocused => false;

  /// Whether the shown shell's terminal holds the keyboard.
  bool get terminalFocused => false;

  /// Whether keystrokes reach the chat.
  bool get keysInChat => chatFocused && !terminalFocused;

  /// Whether keystrokes reach the workspace's own keys.
  bool get keysInWorkspace => workspaceFocused && !terminalFocused;

  /// Whether the workspace draws lit: it or a terminal in it has the keys.
  bool get workspaceLit => workspaceFocused || terminalFocused;

  /// A session that vanished underneath us — closed by someone other than
  /// [CloseTab] — folds its tab away here.
  Transition _onRosterUpdated(RosterUpdated input) {
    final strip = tabIds;
    data.shells = input.shells;
    output(const StateUpdated());
    final active = data.activeShellId;
    if (active != null &&
        !input.shells.any((summary) => summary.id == active)) {
      return _shownShellGone(strip, active);
    }
    return toSelf();
  }

  /// A shell that left the screen hands its place to the nearest tab still
  /// open along [strip]: those after it first, then those before it, else
  /// Details. A terminal that had the keys hands them to the workspace.
  Transition _shownShellGone(List<String> strip, ShellSessionId gone) {
    final position = strip.indexOf(gone);
    final open = tabIds;
    _showTab(
      [
        ...strip.skip(position + 1),
        ...strip.take(position).toList().reversed,
      ].firstWhere(open.contains, orElse: () => detailsTabId),
    );
    return terminalFocused ? to<WorkspaceFocusedState>() : toSelf();
  }

  /// Shows the tab [id], which must be one of [tabIds].
  void _showTab(String id) {
    if (data.shells.any((summary) => summary.id == id)) {
      data.activeShellId = id;
    } else {
      data
        ..activeShellId = null
        ..activePinnedId = id;
    }
  }

  /// A chip click shows the tab and gives the workspace the keys.
  Transition _onSelectTab(SelectTab input) {
    if (!tabIds.contains(input.id)) return toSelf();
    _showTab(input.id);
    if (!data.open) _setOpen(true);
    output(const StateUpdated());
    return to<WorkspaceFocusedState>();
  }

  /// The selection's pinned tabs changed underneath us.
  Transition _onPinnedTabsSynced(PinnedTabsSynced input) {
    if (_sameIds(data.pinnedIds, input.pinnedIds)) return toSelf();
    data.pinnedIds = input.pinnedIds;
    if (!input.pinnedIds.contains(data.activePinnedId)) {
      data.activePinnedId = _preferredPinnedId;
    }
    output(const StateUpdated());
    return toSelf();
  }

  /// A row the inspector is to show brings the pinned area forward on its
  /// sticky tab, leaving any shell tab running behind it. The keys stay
  /// where they are: a click moved them already, and a key press stepping
  /// the selection from inside the workspace keeps them there.
  Transition _onPinnedAreaShown(PinnedAreaShown input) {
    _showPinnedArea();
    return toSelf();
  }

  void _showPinnedArea() {
    data.activeShellId = null;
    if (data.split && !data.open) _setOpen(true);
    output(const StateUpdated());
  }

  Transition _onOpenShell(OpenShell input) {
    final session = shell.openUserShell(
      rows: data.paneRows,
      cols: data.paneCols,
    );
    _setOpen(true);
    data
      ..shells = shell.userShells
      ..activeShellId = session.id;
    output(const StateUpdated());
    return to<TerminalOverWorkspaceState>();
  }

  /// At split sizes, whether the workspace is open is worth remembering.
  void _setOpen(bool open) {
    data.open = open;
    if (data.split) app.rememberWorkspaceOpen(open: open);
  }

  /// A size report changes nothing on screen, so it asks for no rebuild.
  Transition _onPaneSized(PaneSized input) {
    data
      ..paneRows = input.rows
      ..paneCols = input.cols;
    return toSelf();
  }

  /// Closing takes the keys back to the chat; opening over the chat, where
  /// the chat leaves the screen, hands them to the workspace.
  Transition _onToggleOpen(ToggleOpen input) {
    _setOpen(!data.open);
    output(const StateUpdated());
    if (!data.open) return to<ChatFocusedState>();
    return data.split ? toSelf() : to<WorkspaceFocusedState>();
  }

  /// Each side of the breakpoint gets its default: the workspace beside the
  /// chat at split sizes, as it was last left there; the chat alone, with
  /// the keys, below them. A shell tab steps back behind the pinned area so
  /// the next split shows it again.
  Transition _onSplitSizeChanged(SplitSizeChanged input) {
    data
      ..split = input.split
      ..open = input.split && (app.uiState.workspaceOpen ?? true);
    output(const StateUpdated());
    if (input.split) return toSelf();
    data.activeShellId = null;
    return to<ChatFocusedState>();
  }

  Transition _onSplitDragged(SplitDragged input) {
    data.splitFraction = input.fraction;
    output(const StateUpdated());
    return toSelf();
  }

  Transition _onSplitDragEnded(SplitDragEnded input) {
    final fraction = data.splitFraction;
    if (fraction != null) app.rememberWorkspaceSplit(fraction);
    return toSelf();
  }

  /// Stepping along the strip shows each tab in turn, the workspace on
  /// screen with the keys; a shell tab is shown without its terminal taking
  /// them. Below the split the strip is the pinned tabs alone.
  Transition _onNextTab(NextTab input) {
    final ids = data.split ? tabIds : data.pinnedIds;
    final next = ids[_wrapped(ids.indexOf(activeId) + 1, ids.length)];
    if (next == activeId && data.open) return to<WorkspaceFocusedState>();
    _showTab(next);
    if (!data.open) _setOpen(true);
    output(const StateUpdated());
    return to<WorkspaceFocusedState>();
  }

  /// View zero is Chat, the workspace closed and the keys in the chat; the
  /// rest are the pinned tabs with the workspace open on them.
  Transition _onCycleView(CycleView input) {
    final views = data.pinnedIds.length + 1;
    final current = data.open ? 1 + data.pinnedIds.indexOf(activeId) : 0;
    final next = _wrapped(current + input.delta, views);
    output(const StateUpdated());
    if (next == 0) {
      _setOpen(false);
      return to<ChatFocusedState>();
    }
    _setOpen(true);
    data
      ..activeShellId = null
      ..activePinnedId = data.pinnedIds[next - 1];
    return to<WorkspaceFocusedState>();
  }

  static int _wrapped(int index, int length) => index % length;

  Transition _onCloseTab(CloseTab input) => _close(input.id);

  Transition _onCloseShownShell(CloseShownShell input) =>
      switch (data.activeShellId) {
        final shown? => _close(shown),
        null => toSelf(),
      };

  /// A closed tab that was on screen hands its place to its neighbour.
  Transition _close(ShellSessionId id) {
    if (!data.shells.any((summary) => summary.id == id)) return toSelf();
    final strip = tabIds;
    unawaited(shell.close(id));
    data.shells = [
      for (final summary in data.shells)
        if (summary.id != id) summary,
    ];
    output(const StateUpdated());
    if (data.activeShellId != id) return toSelf();
    return _shownShellGone(strip, id);
  }

  /// A click gives the pane it landed in the keys; one on a terminal gives
  /// the terminal the keys without moving them between the panes.
  Transition _onClickedAt(ClickedAt input) {
    data.pressFocusedChat = input.region == ClickRegion.chat && !chatFocused;
    return _focusAt(input.region);
  }

  Transition _focusAt(ClickRegion region) => switch (region) {
    ClickRegion.chat => to<ChatFocusedState>(),
    ClickRegion.workspace => to<WorkspaceFocusedState>(),
    ClickRegion.terminal when data.activeShellId == null =>
      to<WorkspaceFocusedState>(),
    ClickRegion.terminal =>
      chatFocused
          ? to<TerminalOverChatState>()
          : to<TerminalOverWorkspaceState>(),
    ClickRegion.elsewhere => toSelf(),
  };

  /// The pane with the keys decides where Tab sends them.
  Transition _onToggleFocus(ToggleFocus input) => toSelf();

  Transition _onFocusChat(FocusChat input) => _focusChat();

  Transition _focusChat() {
    if (!data.split) _setOpen(false);
    output(const StateUpdated());
    return to<ChatFocusedState>();
  }

  /// With a shell shown, its terminal takes the keys.
  Transition _onToggleTerminalInput(ToggleTerminalInput input) =>
      data.activeShellId == null ? toSelf() : to<TerminalOverWorkspaceState>();
}

/// The chat has the keys.
@model
final class ChatFocusedState extends ShellWorkspaceState {
  ChatFocusedState() {
    onEnter(() => app.focus(KeyFocus.chat));
  }

  @override
  bool get chatFocused => true;

  /// The workspace comes on screen on the tab it last showed and takes the
  /// keys.
  @override
  Transition _onToggleFocus(ToggleFocus input) {
    if (!data.open) _setOpen(true);
    output(const StateUpdated());
    return to<WorkspaceFocusedState>();
  }
}

/// The workspace has the keys: its tabs and the inspector's cursor.
@model
final class WorkspaceFocusedState extends ShellWorkspaceState {
  WorkspaceFocusedState() {
    onEnter(() => app.focus(KeyFocus.workspace));
  }

  @override
  bool get workspaceFocused => true;

  @override
  Transition _onToggleFocus(ToggleFocus input) => _focusChat();
}

/// The shown shell's terminal has the keys, over the pane that had them.
@model
sealed class TerminalFocusedState extends ShellWorkspaceState {
  TerminalFocusedState() {
    onEnter(() => app.focus(KeyFocus.terminal));
  }

  @override
  bool get terminalFocused => true;

  /// Hands the keys back to the pane that had them.
  Transition release();

  @override
  Transition _onToggleTerminalInput(ToggleTerminalInput input) => release();

  /// The shell tab steps back, so the terminal gives up the keys.
  @override
  Transition _onPinnedAreaShown(PinnedAreaShown input) {
    _showPinnedArea();
    return release();
  }
}

/// The terminal took the keys from the chat, which gets them back.
@model
final class TerminalOverChatState extends TerminalFocusedState {
  @override
  bool get chatFocused => true;

  @override
  Transition release() => to<ChatFocusedState>();
}

/// The terminal took the keys from the workspace, which gets them back.
@model
final class TerminalOverWorkspaceState extends TerminalFocusedState {
  @override
  bool get workspaceFocused => true;

  @override
  Transition release() => to<WorkspaceFocusedState>();
}
