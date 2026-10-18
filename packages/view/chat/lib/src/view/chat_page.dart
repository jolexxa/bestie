import 'dart:async';
import 'dart:math' as math;

import 'package:bestie_chat_use_case/bestie_chat_use_case.dart';
import 'package:bestie_chat_view/src/state/chat_cubit.dart';
import 'package:bestie_chat_view/src/state/chat_logic.dart';
import 'package:bestie_chat_view/src/state/chat_output.dart'
    show
        ChatOutput,
        ConversationSwitched,
        CursorMoved,
        ItemSelected,
        MessageAccepted,
        StateUpdated,
        TurnErrorLog;
import 'package:bestie_chat_view/src/state/composer_mode.dart';
import 'package:bestie_chat_view/src/state/selection/selection_position.dart';
import 'package:bestie_chat_view/src/view/components/components.dart';
import 'package:bestie_chat_view/src/view/components/floating_label.dart';
import 'package:bestie_chat_view/src/view/details/item_details.dart'
    show DetailsTab, DetailsView;
import 'package:bestie_chat_view/src/view/details/item_details_mapping.dart';
import 'package:bestie_chat_view/src/workspace/shell_workspace.dart';
import 'package:bestie_chat_view/src/workspace/state/shell_workspace_cubit.dart';
import 'package:bestie_chat_view/src/workspace/state/shell_workspace_state.dart';
import 'package:bestie_provider_use_case/bestie_provider_use_case.dart';
import 'package:bestie_sandbox_use_case/bestie_sandbox_use_case.dart';
import 'package:bestie_shell_use_case/bestie_shell_use_case.dart';
import 'package:bestie_tools_use_case/bestie_tools_use_case.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:blocterm/blocterm.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:markdown_highlighted/markdown_highlighted.dart';
import 'package:nocterm/nocterm.dart' hide MarkdownStyleSheet, MarkdownText;
import 'package:platform_repository/platform_repository.dart';

/// Wires a [ChatCubit] for the surrounding [BuildContext].
///
/// Reads [ChatUseCase] and friends from the ambient `RepositoryProvider`s.
/// Schedules initialization via microtask so
/// the cubit can be provided to the widget tree before the first
/// input fires.
ChatCubit _createChatCubit(BuildContext context) {
  final useCase = RepositoryProvider.of<ChatUseCase>(context);
  final providerUseCase = RepositoryProvider.of<ProviderUseCase>(context);
  final toolsUseCase = RepositoryProvider.of<ToolsUseCase>(context);
  final sandboxUseCase = RepositoryProvider.of<SandboxUseCase>(context);

  final logic = ChatLogic(
    useCase: useCase,
    providerUseCase: providerUseCase,
    toolsUseCase: toolsUseCase,
    sandboxUseCase: sandboxUseCase,
  );

  final chatCubit = ChatCubit(logic: logic);
  unawaited(Future.microtask(chatCubit.initialize));
  return chatCubit;
}

/// Whether the workspace fits beside the chat at [width].
bool splitAt(WidthClass width) => width == WidthClass.m;

/// Where the chat text and the workspace sit on a split screen [width]
/// columns wide, so the top bar lines up with them. The chat list's
/// scrollbar is the split's handle, so the text ends a rail inset before it.
TopBarGeometry splitGeometry({required int width, required double? fraction}) {
  final leftWidth = SplitPane.leftWidth(total: width, fraction: fraction);
  return TopBarGeometry(
    contentLeft: WidthClass.m.sidePadding,
    contentRight: leftWidth - handleWidth - ScrollableShell.railInset,
    workspaceLeft: leftWidth + insetPadding,
  );
}

@view
class ChatPageView extends StatelessComponent {
  const ChatPageView({super.key});

  @override
  Component build(BuildContext context) {
    return BlocProvider<ChatCubit>.create(
      create: _createChatCubit,
      child: Builder(
        builder: (context) =>
            ChatPage(workspaceOpen: splitAt(SizeClass.of(context).width)),
      ),
    );
  }
}

@view
class ChatPage extends StatefulComponent {
  const ChatPage({required this.workspaceOpen, super.key});

  /// Whether the workspace starts on screen.
  final bool workspaceOpen;

  /// The single-view switcher's first entry: the chat alone.
  static const String chatViewLabel = 'Chat';

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final ViewportListScrollController _scrollController =
      ViewportListScrollController();
  final TextEditingController _textController = TextEditingController();

  // Stable across swaps.
  final GlobalKey _mascotKey = GlobalKey();

  late final ChatCubit _chatCubit;

  /// The tab host beside the chat list. Owned here rather than by
  /// [ShellWorkspace] so the page — the common ancestor of both view models —
  /// can pull the details tab forward when the user selects a message.
  late final ShellWorkspaceCubit _workspaceCubit;

  /// The page's subscription to the chat's outputs, for the signals it has to
  /// act on: clearing the input, scrolling to the cursor, showing a banner.
  late final StreamSubscription<ChatOutput> _chatOutputs;

  /// The chat's share of a split screen once the handle has been dragged;
  /// null keeps the chat-first default.
  double? _splitFraction;

  /// The width class last seen, to notice the screen crossing the split
  /// breakpoint.
  WidthClass? _widthClass;

  /// Built once and handed to every rebuild by identity, so a chat state tick
  /// — one per streamed token — stops at this boundary instead of repainting
  /// a live terminal. Only the pinned tabs listen to chat state, and they
  /// aren't even built while a shell tab is on screen.
  late final Component _workspacePane = Builder(
    builder: (context) => ShellWorkspace(
      cubit: _workspaceCubit,
      active: Provider.of<RouterContext>(context).focusFor(AppMode.chat),
      pinnedTabs: _pinnedTabs,
    ),
  );

  late final List<WorkspacePinnedTab> _pinnedTabs = [
    WorkspacePinnedTab(
      id: propertiesTabId,
      label: '{ }',
      child: BlocBuilder<ChatCubit, ChatState>(
        bloc: _chatCubit,
        builder: (context, state) => MessageDetailsPane(
          selected: state.selectedTimelineItem,
          agentId: state.viewedSessionId,
          tab: DetailsTab.properties,
          view: state.debugView ? DetailsView.debug : DetailsView.normal,
          onToggleDebug: _chatCubit.toggleDebugView,
        ),
      ),
    ),
    WorkspacePinnedTab(
      id: detailsTabId,
      label: 'Details',
      child: BlocBuilder<ChatCubit, ChatState>(
        bloc: _chatCubit,
        builder: (context, state) => MessageDetailsPane(
          selected: state.selectedTimelineItem,
          agentId: state.viewedSessionId,
          view: state.debugView ? DetailsView.debug : DetailsView.normal,
          onToggleDebug: _chatCubit.toggleDebugView,
        ),
      ),
    ),
  ];

  String _pinnedLabel(String id) =>
      _pinnedTabs.firstWhere((tab) => tab.id == id).label;

  @override
  void initState() {
    super.initState();
    _workspaceCubit = ShellWorkspaceCubit(
      logic: ShellWorkspaceLogic(
        shell: RepositoryProvider.of<ShellUseCase>(context),
        open: component.workspaceOpen,
      ),
    );
    _chatCubit = BlocProvider.of<ChatCubit>(context, listen: false);
    _chatOutputs = _chatCubit.outputsOf<ChatOutput>().listen(_onChatOutput);
  }

  /// Crossing the split breakpoint hands the workspace that side's default.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final width = SizeClass.of(context).width;
    final previous = _widthClass;
    _widthClass = width;
    if (previous == null || splitAt(previous) == splitAt(width)) return;
    _workspaceCubit.splitSizeChanged(split: splitAt(width));
  }

  /// The signals a rebuild cannot carry. Sealed, so an output added later
  /// makes this switch fail to compile until the page has said whether the
  /// page is the thing that should act on it.
  void _onChatOutput(ChatOutput output) {
    switch (output) {
      case MessageAccepted():
        _textController.clear();
      case ConversationSwitched(:final replacement):
        _onConversationSwitched(replacement);
        _syncPinnedTabs();
      case ItemSelected():
        _onItemSelected();
      case CursorMoved(:final position):
        _syncPinnedTabs();
        _onCursorMoved(position);
      case StateUpdated() || TurnErrorLog():
        break;
    }
  }

  @override
  void dispose() {
    unawaited(_chatOutputs.cancel());
    unawaited(_workspaceCubit.close());
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  /// Picking a message is a request to read it, so the pinned area comes
  /// forward — even when a shell tab was covering it — on its sticky tab.
  void _onItemSelected() {
    _syncPinnedTabs();
    _workspaceCubit.showPinnedArea();
  }

  /// Tells the workspace which pinned tabs the current selection can show.
  void _syncPinnedTabs() {
    final details = _chatCubit.state.selectedTimelineItem?.details;
    final hasProperties = details?.properties.isNotEmpty ?? false;
    final hasContent = details?.content.isNotEmpty ?? false;
    _workspaceCubit.syncPinnedTabs([
      if (hasProperties) propertiesTabId,
      if (hasContent || !hasProperties) detailsTabId,
    ]);
  }

  void _onConversationSwitched(ConversationReplacement replacement) {
    if (replacement case RewoundToMessage(:final message)) {
      _textController
        ..text = message
        ..selection = TextSelection.collapsed(offset: message.length);
    }
    if (!mounted) return;
    BannerNotifier.of(context).show(
      BannerNotification(
        message: switch (replacement) {
          StartedFresh() => 'New conversation started',
          LoadedFromDisk() => 'Conversation loaded',
          RewoundToMessage() => 'Rewound to your message',
        },
        icon: '✦',
        style: BannerStyle.info,
      ),
    );
  }

  void _onCursorMoved(SelectionPosition position) {
    // Defer until after the next render so a tail-following cursor
    // that just rode onto a freshly-arrived item (e.g. the user's
    // just-sent message) finds the item laid out.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scrollController.ensureIndexVisible(index: position.itemIndex);
    });
  }

  void _sendMessage() => _chatCubit.submit(_textController.text);

  static const double _pageFraction = 0.25;

  /// Steps the cursor onto the neighboring message when that message starts
  /// on screen; otherwise scrolls a quarter viewport, which is how a message
  /// taller than the viewport gets read. A cursor that drifted off screen
  /// first snaps back onto the visible edge.
  void _page(ChatState state, {required bool up}) {
    final itemCount = state.timelineItems.length;
    final selected = state.effectiveSelectedIndex;
    if (!_scrollController.isItemVisible(selected)) {
      final edge = up
          ? _scrollController.firstVisibleIndex
          : _scrollController.lastVisibleIndex;
      if (edge != null) _chatCubit.selectVisibleItem(edge);
      return;
    }
    final neighbor = up ? selected - 1 : selected + 1;
    final neighborExists = neighbor >= 0 && neighbor < itemCount;
    if (neighborExists && _scrollController.isItemStartVisible(neighbor)) {
      _chatCubit.revealTimelineItem(neighbor);
      return;
    }
    _scrollController.pageBy(_pageFraction, up: up);
  }

  /// Selects the item before or after the selection, scrolling the chat to
  /// it so it is in place once the inspector steps aside.
  void _step(ChatState state, {required bool up}) {
    final neighbor = state.effectiveSelectedIndex + (up ? -1 : 1);
    if (neighbor < 0 || neighbor >= state.timelineItems.length) return;
    _chatCubit.revealTimelineItem(neighbor);
  }

  /// Whether the inspector covers the chat: one view at a time, and a
  /// pinned tab on screen.
  bool _inspecting(ShellWorkspaceState workspace, {required bool split}) =>
      !split &&
      workspace.open &&
      workspace.pinnedIds.contains(workspace.activeId);

  void _insertNewline() {
    final text = _textController.text;
    final selection = _textController.selection;
    final start = selection.start.clamp(0, text.length);
    final end = selection.end.clamp(0, text.length);
    _textController.text =
        '${text.substring(0, start)}\n${text.substring(end)}';
    _textController.selection = TextSelection.collapsed(offset: start + 1);
  }

  /// While rewinding, the keys belong to the pick: nothing else is on offer.
  List<KeyAction> _buildRewindActions(ChatState state) => [
    KeyAction(
      label: 'Pick',
      key: LogicalKey.arrowUp,
      index: 0,
      onActivate: _chatCubit.rewindMoveUp,
    ),
    KeyAction(
      label: 'Pick',
      key: LogicalKey.arrowDown,
      visible: false,
      onActivate: _chatCubit.rewindMoveDown,
    ),
    KeyAction(
      label: 'Rewind',
      key: LogicalKey.enter,
      index: 1,
      onActivate: _chatCubit.confirmRewind,
    ),
    KeyAction(
      label: 'Cancel',
      key: LogicalKey.escape,
      index: 2,
      onActivate: _chatCubit.cancelRewind,
    ),
    ..._pageActions(state, inspecting: false),
  ];

  /// PgUp/PgDn page the chat, or step between items while the inspector
  /// covers it.
  List<KeyAction> _pageActions(ChatState state, {required bool inspecting}) {
    final move = inspecting ? _step : _page;
    final label = inspecting ? 'Item' : 'Page';
    return [
      KeyAction(
        label: label,
        key: LogicalKey.pageUp,
        index: 2,
        onActivate: () => move(state, up: true),
      ),
      KeyAction(
        label: label,
        key: LogicalKey.pageDown,
        visible: false,
        onActivate: () => move(state, up: false),
      ),
    ];
  }

  /// Steps the workspace: along its tabs beside the chat, along the views
  /// Chat → `{ }` → Details when only one fits.
  void _cycleWorkspace(int delta, {required bool split}) => split
      ? _workspaceCubit.cycleTab(delta)
      : _workspaceCubit.cycleView(delta);

  List<KeyAction> _buildActions(
    ChatState state,
    ShellWorkspaceState workspace, {
    required bool split,
  }) {
    if (state.rewinding) return _buildRewindActions(state);
    final composer = state.composer;
    return [
      // ── Chat column ───────────────────────────────
      if (composer is WriteAccessPrompt) ...[
        KeyAction(
          label: 'Allow',
          key: LogicalKey.keyY,
          index: 0,
          onActivate: _chatCubit.allowWriteAccess,
        ),
        KeyAction(
          label: 'Deny',
          key: LogicalKey.keyN,
          index: 1,
          onActivate: _chatCubit.denyWriteAccess,
        ),
        KeyAction(
          label: 'Switch',
          key: LogicalKey.tab,
          index: 2,
          onActivate: _chatCubit.toggleWriteAccessChoice,
        ),
        KeyAction(
          label: 'Switch',
          key: LogicalKey.arrowLeft,
          visible: false,
          onActivate: _chatCubit.toggleWriteAccessChoice,
        ),
        KeyAction(
          label: 'Switch',
          key: LogicalKey.arrowRight,
          visible: false,
          onActivate: _chatCubit.toggleWriteAccessChoice,
        ),
        KeyAction(
          label: 'Confirm',
          key: LogicalKey.enter,
          index: 3,
          onActivate: _chatCubit.confirmWriteAccess,
        ),
      ],
      if (composer is SandboxGate && composer.acceptsEnter)
        KeyAction(
          label: 'Initialize sandbox',
          key: LogicalKey.enter,
          index: 0,
          onActivate: _chatCubit.initializeSandbox,
        ),
      if (!state.isPrimaryTurnActive && !state.loading && composer is Composing)
        KeyAction(
          label: 'Send',
          key: LogicalKey.enter,
          index: 0,
          onActivate: _sendMessage,
          visible: false,
        ),
      KeyAction(
        label: 'Newline',
        key: LogicalKey.keyN,
        ctrl: true,
        index: 1,
        visible: false,
        onActivate: _insertNewline,
      ),
      ..._pageActions(
        state,
        inspecting: _inspecting(workspace, split: split),
      ),
      // ── Workspace ─────────────────────────────────
      // The write-access prompt's Tab wins while it is up; a focused shell
      // pane takes its own keys before any of these.
      if (composer is! WriteAccessPrompt) ...[
        KeyAction(
          label: 'Next tab',
          key: LogicalKey.tab,
          visible: false,
          onActivate: () => _cycleWorkspace(1, split: split),
        ),
        KeyAction(
          label: 'Previous tab',
          key: LogicalKey.tab,
          shift: true,
          visible: false,
          onActivate: () => _cycleWorkspace(-1, split: split),
        ),
      ],
      KeyAction(
        label: 'Workspace',
        key: LogicalKey.keyD,
        ctrl: true,
        visible: false,
        onActivate: _workspaceCubit.toggleOpen,
      ),
      // ── Agent column ──────────────────────────────
      // Esc stops something when there is something to stop: the highlighted
      // subagent while the zone sits on one, otherwise the primary turn. A
      // bare Esc past that goes to the chat, where it stops background jobs
      // and, pressed twice, rewinds. A workspace covering the chat goes first.
      if (!split && workspace.open)
        KeyAction(
          label: 'Chat',
          key: LogicalKey.escape,
          index: 0,
          onActivate: _workspaceCubit.toggleOpen,
        )
      else if (state.zoneHighlightsSubagent)
        KeyAction(
          label: 'Stop',
          key: LogicalKey.escape,
          index: 0,
          onActivate: _chatCubit.stopHighlightedSubagent,
        )
      else if (_escStopsTurn(state, workspace, split: split))
        KeyAction(
          label: 'Stop',
          key: LogicalKey.escape,
          index: 0,
          onActivate: _chatCubit.cancel,
        )
      else if (state.activeJobs > 0)
        KeyAction(
          label: 'Stop jobs',
          key: LogicalKey.escape,
          index: 0,
          onActivate: _chatCubit.escapePressed,
        )
      else if (state.canRewind)
        KeyAction(
          label: 'Rewind',
          key: LogicalKey.escape,
          index: 0,
          visible: false,
          onActivate: _chatCubit.escapePressed,
        ),
      KeyAction(
        label: 'Think',
        key: LogicalKey.keyT,
        ctrl: true,
        visible: false,
        index: 1,
        onActivate: _chatCubit.cycleReasoning,
      ),
      KeyAction(
        label: 'Clear',
        key: LogicalKey.keyR,
        ctrl: true,
        visible: false,
        index: 2,
        onActivate: _chatCubit.clear,
      ),
      KeyAction(
        label: 'Dbg',
        key: LogicalKey.keyF,
        ctrl: true,
        visible: false,
        index: 3,
        onActivate: _chatCubit.toggleDebugView,
      ),
      // ── Subagent column (zone pseudo-focus) ───────
      // Keys are consumed first by the zone's SelectableHandler; this entry
      // is a footer hint (and a harmless fallback if the binding is absent).
      if (state.zoneActive)
        KeyAction(
          label: 'Browse',
          key: LogicalKey.arrowUp,
          index: 0,
          onActivate: _chatCubit.moveSubagentUp,
        ),
    ];
  }

  /// Whether Esc stops the primary turn: nothing covering the chat, no
  /// subagent highlighted, and no shell holding the keys.
  bool _escStopsTurn(
    ChatState state,
    ShellWorkspaceState workspace, {
    required bool split,
  }) =>
      state.isPrimaryTurnActive &&
      !state.zoneHighlightsSubagent &&
      !workspace.terminalFocused &&
      (split || !workspace.open);

  Component _buildChatList(
    ChatState state, {
    required WidthClass widthClass,
    required bool stoppable,
  }) {
    final timeline = state.timelineItems;
    final turns = TimelineTurns(timeline);
    final selectedIndex = state.effectiveSelectedIndex;
    final itemCount = timeline.isEmpty ? 1 : timeline.length;
    final theme = AppTheme.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final column = chatColumn(
          width:
              constraints.maxWidth.toInt() -
              scrollbarWidth -
              ScrollableShell.railInset,
          sidePadding: widthClass.sidePadding,
          labelWidth: Speaker.labelWidth,
        );
        final list = ScrollableListShell(
          controller: _scrollController,
          itemCount: itemCount,
          cacheExtent: 20,
          enableSelection: true,
          onSelectionCompleted: (text) =>
              RepositoryProvider.of<OSPlatformRepository>(
                context,
              ).copyToClipboard(text),
          itemBuilder: (context, index) {
            if (timeline.isEmpty) {
              return const Center(child: Text('No messages yet.'));
            }
            final item = timeline[index];
            final isSelected = index == selectedIndex;
            final isUserMessage =
                item is MessageTimelineItem && item.role == Role.user;
            // Rewinding is a choice among the user's own messages: only
            // those answer to the mouse, every one reserves the rows a box
            // takes, and the chosen one is boxed in the alert color.
            final pickable = state.rewinding && isUserMessage;
            final clickable = !state.rewinding || isUserMessage;

            final row = Hoverable(
              onTap: clickable
                  ? () => _chatCubit.selectTimelineItem(index)
                  : null,
              builder: (context, {required hovered}) => TimelineRow(
                column: column,
                speaker: turns.turnStartAt(index),
                running: turns.spinsAt(index),
                turnSelected: turns.sharesTurn(index, selectedIndex),
                highlight: isSelected
                    ? RowHighlight.selected
                    : hovered
                    ? RowHighlight.hovered
                    : RowHighlight.none,
                rimmed: pickable,
                frame: pickable && isSelected ? theme.danger.text : null,
                lead: _leadOf(
                  item,
                  state,
                  selected: isSelected,
                  stoppable: stoppable,
                ),
                body: _bodyOf(item),
              ),
            );
            if (!turns.gapAbove(index)) return row;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [const SizedBox(height: 1), row],
            );
          },
        );
        if (timeline.isEmpty || state.rewinding) return list;
        return Stack(
          children: [
            list,
            Positioned(
              left: 0,
              top: 0,
              right: 0,
              child: Padding(
                padding: EdgeInsets.only(
                  right: (scrollbarWidth + ScrollableShell.railInset)
                      .toDouble(),
                ),
                child: ListenableBuilder(
                  listenable: _scrollController,
                  // Built during layout so it reads this frame's placements.
                  builder: (context, _) => LayoutBuilder(
                    builder: (context, _) => _buildFloatingHeader(
                      state,
                      turns: turns,
                      column: column,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// The label of the turn at the viewport's top, floated over the list.
  Component _buildFloatingHeader(
    ChatState state, {
    required TimelineTurns turns,
    required ChatColumn column,
  }) {
    final floating = FloatingLabel.over(
      turns,
      first: _scrollController.firstItemInView,
      placementOf: _scrollController.itemInView,
      selectedIndex: state.effectiveSelectedIndex,
      hanging: column.hanging,
    );
    if (floating is! FloatingLabelShown) return const SizedBox();
    final label = TimelineRow(
      column: column,
      speaker: floating.speaker,
      running: floating.running,
      highlight: RowHighlight.none,
      turnSelected: floating.turnSelected,
      lead: const SizedBox(height: 1),
    );
    final tappable = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _chatCubit.selectTimelineItem(floating.turnFirst),
      child: label,
    );
    return switch (floating) {
      FloatingLabelInMargin() => Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: column.barColumn.toDouble(),
          height: 1,
          child: ClipRect(child: tappable),
        ),
      ),
      FloatingLabelOverContent(:final rows) => Container(
        height: rows.toDouble(),
        color: AppTheme.of(context).surfaceBase,
        child: tappable,
      ),
    };
  }

  /// The one-line lead of a timeline row.
  Component? _leadOf(
    TimelineItem item,
    ChatState state, {
    required bool selected,
    required bool stoppable,
  }) => switch (item) {
    CompactionMarkerTimelineItem() => CompactionMarkerView(
      item,
      selected: selected,
    ),
    BackgroundJobTimelineItem(:final id) ||
    JobReportTimelineItem(:final id) ||
    ToolActivityTimelineItem(:final id) => ActivityStubItemView(
      item,
      selected: selected,
      stoppable: stoppable,
      key: ValueKey(id),
    ),
    ModelCardTimelineItem(:final id, :final card) => ModelCardItem(
      key: ValueKey(id),
      card: card,
      selected: selected,
    ),
    ReasoningStubTimelineItem(:final id, :final running) => ReasoningRow(
      key: ValueKey(id),
      stat: item.stat,
      running: running,
      snippet: running ? state.reasoningSnippet : null,
      prefillFraction: item.prefillFraction,
      stoppable: stoppable,
    ),
    ToolCallDraftTimelineItem(:final id) => ToolCallDraftItemView(
      item,
      stoppable: stoppable,
      key: ValueKey(id),
    ),
    MessageTimelineItem(:final id, reasoning: final reasoning?) => ReasoningRow(
      key: ValueKey('$id#reasoning'),
      stat: reasoning.stat,
      running: false,
    ),
    MessageTimelineItem() || NoticeTimelineItem() => null,
  };

  /// The block of a timeline row: a message's text or a notice.
  Component? _bodyOf(TimelineItem item) => switch (item) {
    MessageTimelineItem(:final id) => MessageItem(
      key: ValueKey(id),
      item: item,
    ),
    NoticeTimelineItem(:final id, :final text) => MarkdownView(
      text,
      key: ValueKey(id),
    ),
    _ => null,
  };

  /// Row 0 of the page: the brand, the workspace's tabs or the view switcher,
  /// and the config gear.
  Component _buildTopBar(
    BuildContext context,
    ShellWorkspaceState workspace, {
    required bool split,
    required int width,
  }) => TopBar(
    content: split
        ? _splitContent(workspace, width: width)
        : _viewsContent(workspace),
    onConfig: Provider.of<RouterContext>(context).toggleConfig,
  );

  SplitContent _splitContent(
    ShellWorkspaceState workspace, {
    required int width,
  }) => SplitContent(
    geometry: splitGeometry(width: width, fraction: _splitFraction),
    collapsed: !workspace.open,
    onToggle: _workspaceCubit.toggleOpen,
    tabs: [
      for (final id in workspace.pinnedIds)
        TopBarTab(id: id, label: _pinnedLabel(id)),
      for (final shell in workspace.shells)
        TopBarTab(id: shell.id, label: shell.title, closable: true),
    ],
    activeId: workspace.activeId,
    onSelect: _workspaceCubit.select,
    onClose: _workspaceCubit.closeTab,
    onNew: _workspaceCubit.openShell,
  );

  ViewsContent _viewsContent(ShellWorkspaceState workspace) {
    final activeIndex = workspace.open
        ? 1 + math.max<int>(0, workspace.pinnedIds.indexOf(workspace.activeId))
        : 0;
    return ViewsContent(
      labels: [
        ChatPage.chatViewLabel,
        for (final id in workspace.pinnedIds) _pinnedLabel(id),
      ],
      activeIndex: activeIndex,
      onSelect: (index) => _workspaceCubit.cycleView(index - activeIndex),
      onCycle: _workspaceCubit.cycleView,
    );
  }

  /// The chat beside the workspace at split sizes; whichever is open below.
  Component _buildBody(
    ChatState state,
    ShellWorkspaceState workspace, {
    required bool split,
    required WidthClass widthClass,
  }) {
    final chatList = _buildChatList(
      state,
      widthClass: widthClass,
      stoppable: _escStopsTurn(state, workspace, split: split),
    );
    final workspacePane = Padding(
      padding: EdgeInsets.symmetric(horizontal: insetPadding.toDouble()),
      child: _workspacePane,
    );
    if (!split) {
      if (workspace.open) return workspacePane;
      return chatList;
    }
    return SplitPane(
      left: chatList,
      right: workspacePane,
      fraction: _splitFraction,
      collapsed: !workspace.open,
      onResize: (fraction) => setState(() => _splitFraction = fraction),
    );
  }

  @override
  Component build(BuildContext context) {
    return BlocBuilder<ShellWorkspaceCubit, ShellWorkspaceState>(
      bloc: _workspaceCubit,
      builder: (context, workspace) => BlocBuilder<ChatCubit, ChatState>(
        builder: (context, state) => LayoutBuilder(
          builder: (context, constraints) => _buildPage(
            context,
            state,
            workspace,
            width: constraints.maxWidth.toInt(),
            height: constraints.maxHeight.toInt(),
          ),
        ),
      ),
    );
  }

  Component _buildPage(
    BuildContext context,
    ChatState state,
    ShellWorkspaceState workspace, {
    required int width,
    required int height,
  }) {
    final theme = AppTheme.of(context);
    final sizeClass = SizeClass.of(context);
    final split = splitAt(sizeClass.width);
    final showMascot = split && sizeClass.height == HeightClass.regular;
    final sidePadding = sizeClass.width.sidePadding.toDouble();
    final zoneShowing = state.subagents.isNotEmpty;
    final rows = screenRowsOrder(sizeClass, zone: zoneShowing).fit(height);
    final inputRows = rows.extentOf(ScreenPart.input)!;
    final zoneRows =
        (rows.extentOf(ScreenPart.zoneHeader) ?? 0) +
        (rows.extentOf(ScreenPart.zone) ?? 0);
    final actions = _buildActions(state, workspace, split: split);
    return Container(
      color: theme.surfaceBase,
      child: InputActions(
        actions: actions,
        child: SelectionInputHost(
          child: Builder(
            builder: (ctx) => Focusable(
              focused: Provider.of<RouterContext>(ctx).focusFor(AppMode.chat),
              onKeyEvent: (event) {
                if (SelectionInputHost.of(ctx).tryHandle(event)) {
                  return true;
                }
                return InputActions.dispatch(ctx, event);
              },
              child: Container(
                color: theme.surfaceBase,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (rows.shows(ScreenPart.topBar))
                      _buildTopBar(
                        ctx,
                        workspace,
                        split: split,
                        width: width,
                      ),
                    if (rows.shows(ScreenPart.topGap))
                      const SizedBox(height: 1),
                    Expanded(
                      child: _buildBody(
                        state,
                        workspace,
                        split: split,
                        widthClass: sizeClass.width,
                      ),
                    ),
                    if (rows.shows(ScreenPart.inputGap))
                      const SizedBox(height: 1),
                    Padding(
                      padding: EdgeInsets.only(left: sidePadding),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  height: inputRows.toDouble(),
                                  child: switch (state.composer) {
                                    RewindingComposer() =>
                                      const RewindHintRow(),
                                    ReadOnlyComposer() =>
                                      const SizedBox.shrink(),
                                    WriteAccessPrompt(:final request) =>
                                      WriteAccessPromptRow(
                                        request: request,
                                        choice: state.writeAccessChoice,
                                        onAllow: _chatCubit.allowWriteAccess,
                                        onDeny: _chatCubit.denyWriteAccess,
                                      ),
                                    SandboxGate(:final readiness) =>
                                      SandboxGateRow(readiness: readiness),
                                    Composing() => ChatInputRow(
                                      textController: _textController,
                                      state: state,
                                      onSubmitted: _sendMessage,
                                      onEnterZone: _chatCubit.enterSubagentZone,
                                      rows: inputRows,
                                    ),
                                  },
                                ),
                                if (zoneShowing) ...[
                                  if (rows.shows(ScreenPart.zoneGap))
                                    const SizedBox(height: 1),
                                  SubagentZoneBar(state: state, rows: zoneRows),
                                ],
                              ],
                            ),
                          ),
                          if (showMascot)
                            MascotStatusIndicator(
                              key: _mascotKey,
                              state: state,
                            ),
                        ],
                      ),
                    ),
                    if (rows.shows(ScreenPart.statusGap))
                      const SizedBox(height: 1),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
