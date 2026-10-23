import 'dart:async';
import 'dart:math' as math;

import 'package:agentic_terminal/agentic_terminal.dart'
    show MouseButton, parseHostInput;
import 'package:app_use_case/app_use_case.dart';
import 'package:best_text/best_text.dart';
import 'package:bestie_chat_use_case/bestie_chat_use_case.dart';
import 'package:bestie_chat_view/src/state/chat_cubit.dart';
import 'package:bestie_chat_view/src/state/chat_logic.dart';
import 'package:bestie_chat_view/src/state/chat_output.dart'
    show
        ChatOutput,
        ConversationSwitched,
        CursorMoved,
        DraftRecalled,
        ItemSelected,
        MessageAccepted,
        SelectionRepeated,
        StateUpdated,
        TurnErrorLog;
import 'package:bestie_chat_view/src/state/composer_mode.dart';
import 'package:bestie_chat_view/src/state/inspector/inspector_logic.dart';
import 'package:bestie_chat_view/src/state/selection/selection_position.dart';
import 'package:bestie_chat_view/src/view/components/components.dart';
import 'package:bestie_chat_view/src/view/components/floating_label.dart';
import 'package:bestie_chat_view/src/view/details/item_details.dart'
    show DetailsTab, DetailsView;
import 'package:bestie_chat_view/src/view/details/item_details_mapping.dart';
import 'package:bestie_chat_view/src/view/inspector/inspector_pane.dart';
import 'package:bestie_chat_view/src/workspace/shell_workspace.dart';
import 'package:bestie_chat_view/src/workspace/state/shell_workspace_cubit.dart';
import 'package:bestie_chat_view/src/workspace/state/shell_workspace_input.dart'
    show ClickRegion;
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
import 'package:nocterm/nocterm.dart'
    hide MarkdownStyleSheet, MarkdownText, MouseButton;
import 'package:pl_detection/pl_detection.dart';
import 'package:platform_repository/platform_repository.dart';
import 'package:val_highlight/languages/all.dart';
import 'package:val_highlight/val_highlight.dart';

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
            ChatPage(split: splitAt(SizeClass.of(context).width)),
      ),
    );
  }
}

@view
class ChatPage extends StatefulComponent {
  const ChatPage({required this.split, super.key});

  /// Whether the screen starts wide enough for the workspace beside the chat.
  final bool split;

  /// The single-view switcher's first entry: the chat alone.
  static const String chatViewLabel = 'Chat';

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final ViewportListScrollController _scrollController =
      ViewportListScrollController();

  /// The inspector's scrolls: the thread's, and the item view's.
  final ViewportListScrollController _threadController =
      ViewportListScrollController();
  final AutoScrollController _detailsController = AutoScrollController();
  final EditorController _textController = EditorController();
  final ScrollController _inputScrollController = ScrollController();
  final LanguageRegistry _languages = allLanguagesRegistry();
  final Detector _detector = Detector(detectableLanguages);

  // Stable across swaps.
  final GlobalKey _mascotKey = GlobalKey();

  late final ChatCubit _chatCubit;

  late final AppUseCase _app;

  /// The tab host beside the chat list. Owned here rather than by
  /// [ShellWorkspace] so the page — the common ancestor of both view models —
  /// can pull the details tab forward when the user selects a message.
  late final ShellWorkspaceCubit _workspaceCubit;

  /// The page's subscription to the chat's outputs, for the signals it has to
  /// act on: clearing the input, scrolling to the cursor, showing a banner.
  late final StreamSubscription<ChatOutput> _chatOutputs;

  /// The width class last seen, to notice the screen crossing the split
  /// breakpoint.
  WidthClass? _widthClass;

  /// What the mouse is over, so a raw press can be told apart by pane. The
  /// terminal sits inside the workspace, so it is checked first.
  bool _chatHovered = false;
  bool _workspaceHovered = false;
  bool _terminalHovered = false;

  /// Built once and handed to every rebuild by identity, so a chat state tick
  /// — one per streamed token — stops at this boundary instead of repainting
  /// a live terminal. Only the pinned tabs listen to chat state, and they
  /// aren't even built while a shell tab is on screen.
  late final Component _workspacePane = MouseRegion(
    onEnter: (_) => _workspaceHovered = true,
    onExit: (_) => _workspaceHovered = false,
    child: Builder(
      builder: (context) => ShellWorkspace(
        cubit: _workspaceCubit,
        active: Provider.of<RouterContext>(context).focusFor(AppMode.chat),
        pinnedTabs: _pinnedTabs,
        onTerminalHoverChanged: ({required hovered}) =>
            _terminalHovered = hovered,
      ),
    ),
  );

  late final List<WorkspacePinnedTab> _pinnedTabs = [
    WorkspacePinnedTab(
      id: detailsTabId,
      label: 'Details',
      child: _inspector(DetailsTab.details),
    ),
    WorkspacePinnedTab(
      id: propertiesTabId,
      label: '{ }',
      child: _inspector(DetailsTab.properties),
    ),
  ];

  /// The inspector on one of its faces, lit while the workspace has the keys.
  Component _inspector(DetailsTab tab) =>
      BlocBuilder<ShellWorkspaceCubit, ShellWorkspaceState>(
        bloc: _workspaceCubit,
        builder: (context, workspace) => BlocBuilder<ChatCubit, ChatState>(
          bloc: _chatCubit,
          builder: (context, state) => InspectorPane(
            inspector: state.inspector,
            agentId: state.viewedSessionId,
            tab: tab,
            view: state.debugView ? DetailsView.debug : DetailsView.normal,
            focused: workspace.workspaceFocused,
            threadController: _threadController,
            detailsController: _detailsController,
            onCardCursor: _chatCubit.inspectorPlace,
            onActivateCard: _chatCubit.inspectorActivate,
            onFollowChanged: _onFollowChanged,
            onBack: _chatCubit.inspectorBack,
            onGoLive: _chatCubit.inspectorGoLive,
            onToggleDebug: _chatCubit.toggleDebugView,
          ),
        ),
      );

  /// The mouse scrolled a running thread off its end: the cursor lands on
  /// the last card still in view, so the thread stops following.
  void _onFollowChanged({required bool following}) {
    if (following) return;
    final last = _threadController.lastVisibleIndex;
    if (last != null) _chatCubit.inspectorPlace(last);
  }

  @override
  void initState() {
    super.initState();
    _app = RepositoryProvider.of<AppUseCase>(context);
    _workspaceCubit = ShellWorkspaceCubit(
      logic: ShellWorkspaceLogic(
        shell: RepositoryProvider.of<ShellUseCase>(context),
        app: _app,
        split: component.split,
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
      case DraftRecalled(:final text):
        _textController
          ..text = text
          ..selection = Selection.cursor(text.length);
      case ConversationSwitched(:final replacement):
        _onConversationSwitched(replacement);
        _syncPinnedTabs();
      case ItemSelected():
        _onItemSelected();
      case SelectionRepeated():
        _workspaceCubit.toggleOpen();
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
    _inputScrollController.dispose();
    _scrollController.dispose();
    _threadController.dispose();
    _detailsController.dispose();
    super.dispose();
  }

  /// Picking a message is a request to read it, so the pinned area comes
  /// forward — even when a shell tab was covering it — on its sticky tab.
  void _onItemSelected() {
    _syncPinnedTabs();
    _workspaceCubit.showPinnedArea();
  }

  /// The pinned tabs the inspector's subject can show: `{ }` for a row with
  /// inputs, Details for a row with output and always for a thread.
  void _syncPinnedTabs() {
    final source = _chatCubit.state.inspector.propertiesSource;
    final details = source?.details;
    final hasProperties = details?.properties.isNotEmpty ?? false;
    final hasContent = source == null || details!.content.isNotEmpty;
    _workspaceCubit.syncPinnedTabs([
      if (hasContent || !hasProperties) detailsTabId,
      if (hasProperties) propertiesTabId,
    ]);
  }

  void _onConversationSwitched(ConversationReplacement replacement) {
    if (replacement case RewoundToMessage(:final message)) {
      _textController
        ..text = message
        ..selection = Selection.cursor(message.length);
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

  /// Every raw left press, attributed to the pane under the mouse.
  bool _onRawInput(List<int> bytes) {
    for (final event in parseHostInput(bytes).mouseEvents) {
      if (event.button != MouseButton.left || !event.press) continue;
      _workspaceCubit.clickedAt(_clickRegion);
    }
    return false;
  }

  ClickRegion get _clickRegion => _terminalHovered
      ? ClickRegion.terminal
      : _workspaceHovered
      ? ClickRegion.workspace
      : _chatHovered
      ? ClickRegion.chat
      : ClickRegion.elsewhere;

  void _sendMessage() => _chatCubit.submit(_textController.text);

  static const double _pageFraction = 0.25;

  /// Steps the cursor onto the neighboring message when that message starts
  /// on screen; otherwise scrolls a quarter viewport, which is how a message
  /// taller than the viewport gets read. A cursor that drifted off screen
  /// first snaps back onto the visible edge.
  void _page(ChatState state, {required bool up}) {
    final move = _scrollController.pageMove(
      selected: state.effectiveSelectedIndex,
      count: state.timelineItems.length,
      up: up,
    );
    switch (move) {
      case SnapToEdge(:final index):
        _chatCubit.selectVisibleItem(index);
      case StepTo(:final index):
        _chatCubit.revealTimelineItem(index);
      case ScrollPage() || NoMove():
        _scrollController.pageBy(_pageFraction, up: up);
    }
  }

  /// The same rule along a thread's cards.
  void _pageThread(TurnViewState inspector, {required bool up}) {
    final move = _threadController.pageMove(
      selected: inspector.cursor,
      count: inspector.cards.length,
      up: up,
    );
    switch (move) {
      case SnapToEdge(:final index) || StepTo(:final index):
        _chatCubit.inspectorPlace(index);
      case ScrollPage() || NoMove():
        _threadController.pageBy(_pageFraction, up: up);
    }
  }

  /// Up through an item: its body a row at a time, then onto the way back
  /// when there is one.
  void _itemUp(InspectorState inspector) {
    if (inspector.canClimb && _detailsController.offset <= 0) {
      _chatCubit.inspectorMove(-1);
      return;
    }
    _detailsController.scrollBy(-1);
  }

  /// Down through an item: off the way back into the body, then a row at a
  /// time.
  void _itemDown(InspectorState inspector) {
    if (inspector is DrilledBackLinkState) {
      _chatCubit.inspectorMove(1);
      return;
    }
    _detailsController.scrollBy(1);
  }

  void _pageItem({required bool up}) {
    final rows = _detailsController.viewportDimension * _pageFraction;
    _detailsController.scrollBy(up ? -rows : rows);
  }

  /// Selects the item before or after the selection, scrolling the chat to
  /// it so it is in place once the inspector steps aside.
  void _step(ChatState state, {required bool up}) {
    final neighbor = state.effectiveSelectedIndex + (up ? -1 : 1);
    if (neighbor < 0 || neighbor >= state.timelineItems.length) return;
    _chatCubit.revealTimelineItem(neighbor);
  }

  void _insertNewline() {
    final text = _textController.text;
    final selection = _textController.selection;
    final start = selection.main.start.clamp(0, text.length);
    final end = selection.main.end.clamp(0, text.length);
    _textController.text =
        '${text.substring(0, start)}\n${text.substring(end)}';
    _textController.selection = Selection.cursor(start + 1);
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
    ..._pageActions(state, label: 'Page', move: _page),
  ];

  /// PgUp/PgDn [move] through the chat: paging it, or stepping between
  /// items while the inspector covers it.
  List<KeyAction> _pageActions(
    ChatState state, {
    required String label,
    required void Function(ChatState state, {required bool up}) move,
  }) => [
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

  /// Steps the workspace: along its tabs beside the chat, along the views
  /// Chat → Details → `{ }` when only one fits.
  void _cycleWorkspace(int delta, {required bool split}) => split
      ? _workspaceCubit.cycleTab(delta)
      : _workspaceCubit.cycleView(delta);

  /// Tab from the chat steps into the workspace beside it, or to the next
  /// view when only one fits.
  void _leaveChat(int delta, {required bool split}) => split
      ? _workspaceCubit.enterWorkspace()
      : _workspaceCubit.cycleView(delta);

  /// Ctrl+] as a terminal without the kitty protocol sends it.
  static const LogicalKey _groupSeparator = LogicalKey(0x1D, 'groupSeparator');

  List<KeyAction> _buildActions(
    ChatState state,
    ShellWorkspaceState workspace, {
    required bool split,
  }) {
    if (state.rewinding) return _buildRewindActions(state);
    final composer = state.composer;
    return [
      // ── The write-access prompt, wherever the keys are ──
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
      if (workspace.keysInWorkspace)
        ..._workspaceActions(state, workspace, split: split)
      else
        ..._chatActions(state, workspace, split: split),
      KeyAction(
        label: 'Workspace',
        key: LogicalKey.keyD,
        ctrl: true,
        visible: false,
        onActivate: _app.toggleWorkspace,
      ),
      KeyAction(
        label: 'Dbg',
        key: LogicalKey.keyF,
        ctrl: true,
        visible: false,
        index: 3,
        onActivate: _chatCubit.toggleDebugView,
      ),
      if (workspace.activeShell != null) ...[
        KeyAction(
          label: 'Shell keys',
          key: LogicalKey.bracketRight,
          ctrl: true,
          visible: false,
          onActivate: _workspaceCubit.toggleTerminalInput,
        ),
        KeyAction(
          label: 'Shell keys',
          key: _groupSeparator,
          visible: false,
          onActivate: _workspaceCubit.toggleTerminalInput,
        ),
      ],
    ];
  }

  /// The keys while the chat has them.
  List<KeyAction> _chatActions(
    ChatState state,
    ShellWorkspaceState workspace, {
    required bool split,
  }) {
    final composer = state.composer;
    return [
      if (composer is SandboxGate && composer.acceptsEnter)
        KeyAction(
          label: 'Initialize sandbox',
          key: LogicalKey.enter,
          index: 0,
          onActivate: _chatCubit.initializeSandbox,
        ),
      if (!state.loading && composer is Composing)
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
      ..._pageActions(state, label: 'Page', move: _page),
      // The write-access prompt's Tab wins while it is up.
      if (composer is! WriteAccessPrompt) ...[
        KeyAction(
          label: 'Workspace',
          key: LogicalKey.tab,
          visible: false,
          onActivate: () => _leaveChat(1, split: split),
        ),
        KeyAction(
          label: 'Workspace',
          key: LogicalKey.tab,
          shift: true,
          visible: false,
          onActivate: () => _leaveChat(-1, split: split),
        ),
      ],
      // Esc stops something when there is something to stop: the highlighted
      // subagent while the zone sits on one, otherwise the primary turn. A
      // bare Esc past that goes to the chat, where it stops background jobs
      // and, pressed twice, rewinds.
      if (state.zoneHighlightsSubagent)
        KeyAction(
          label: 'Stop',
          key: LogicalKey.escape,
          index: 0,
          onActivate: _chatCubit.stopHighlightedSubagent,
        )
      else if (_escStopsTurn(state, workspace))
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

  /// The keys while the workspace has them.
  List<KeyAction> _workspaceActions(
    ChatState state,
    ShellWorkspaceState workspace, {
    required bool split,
  }) {
    final inspector = state.inspector;
    final onPinned = workspace.activeShell == null;
    final climbs = onPinned && inspector.canClimb;
    return [
      if (onPinned && inspector is TurnViewState) ...[
        KeyAction(
          label: 'Card',
          key: LogicalKey.arrowUp,
          index: 0,
          onActivate: () => _chatCubit.inspectorMove(-1),
        ),
        KeyAction(
          label: 'Card',
          key: LogicalKey.arrowDown,
          visible: false,
          onActivate: () => _chatCubit.inspectorMove(1),
        ),
        KeyAction(
          label: 'Follow',
          key: LogicalKey.end,
          visible: false,
          onActivate: _chatCubit.inspectorResumeFollowing,
        ),
        if (split) ...[
          KeyAction(
            label: 'Page',
            key: LogicalKey.pageUp,
            visible: false,
            onActivate: () => _pageThread(inspector, up: true),
          ),
          KeyAction(
            label: 'Page',
            key: LogicalKey.pageDown,
            visible: false,
            onActivate: () => _pageThread(inspector, up: false),
          ),
        ],
      ],
      if (onPinned && inspector is ItemViewState) ...[
        KeyAction(
          label: 'Scroll',
          key: LogicalKey.arrowUp,
          visible: false,
          onActivate: () => _itemUp(inspector),
        ),
        KeyAction(
          label: 'Scroll',
          key: LogicalKey.arrowDown,
          visible: false,
          onActivate: () => _itemDown(inspector),
        ),
        KeyAction(
          label: 'End',
          key: LogicalKey.end,
          visible: false,
          onActivate: _detailsController.scrollToBottom,
        ),
        if (split) ...[
          KeyAction(
            label: 'Page',
            key: LogicalKey.pageUp,
            visible: false,
            onActivate: () => _pageItem(up: true),
          ),
          KeyAction(
            label: 'Page',
            key: LogicalKey.pageDown,
            visible: false,
            onActivate: () => _pageItem(up: false),
          ),
        ],
      ],
      if (onPinned)
        KeyAction(
          label: 'Open',
          key: LogicalKey.enter,
          index: 1,
          visible: inspector is TurnViewState,
          onActivate: _chatCubit.inspectorActivate,
        ),
      if (onPinned && !split)
        ..._pageActions(state, label: 'Item', move: _step),
      KeyAction(
        label: climbs ? 'Back' : 'Chat',
        key: LogicalKey.escape,
        index: 2,
        onActivate: climbs
            ? _chatCubit.inspectorBack
            : _workspaceCubit.focusChat,
      ),
      if (state.composer is! WriteAccessPrompt) ...[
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
    ];
  }

  /// Whether Esc stops the primary turn: the keys in the chat and no
  /// subagent highlighted.
  bool _escStopsTurn(ChatState state, ShellWorkspaceState workspace) =>
      state.isPrimaryTurnActive &&
      !state.zoneHighlightsSubagent &&
      workspace.keysInChat;

  Component _buildChatList(
    ChatState state, {
    required ChatColumn column,
    required bool stoppable,
  }) {
    final timeline = state.timeline;
    final items = timeline.items;
    final selectedIndex = state.effectiveSelectedIndex;
    final itemCount = items.isEmpty ? 1 : items.length;
    final theme = AppTheme.of(context);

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
        if (items.isEmpty) {
          return const Center(child: Text('No messages yet.'));
        }
        final item = items[index];
        final isSelected = index == selectedIndex;
        final rewindTarget = timeline.opensTurn(index);
        // Rewinding is a choice among the messages that opened a turn: only
        // those answer to the mouse, every one reserves the rows a box
        // takes, and the chosen one is boxed in the alert color.
        final pickable = state.rewinding && rewindTarget;
        final clickable = !state.rewinding || rewindTarget;

        final row = Hoverable(
          onTap: clickable ? () => _chatCubit.selectTimelineItem(index) : null,
          builder: (context, {required hovered}) => TimelineRow(
            column: column,
            role: timeline.labelAt(index),
            running: timeline.spinsAt(index),
            spanSelected: timeline.sharesSpan(index, selectedIndex),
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
        if (!timeline.gapAbove(index)) return row;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [const SizedBox(height: 1), row],
        );
      },
    );
    if (items.isEmpty || state.rewinding) return list;
    return Stack(
      children: [
        list,
        Positioned(
          left: 0,
          top: 0,
          right: 0,
          child: Padding(
            padding: EdgeInsets.only(
              right: (scrollbarWidth + ScrollableShell.railInset).toDouble(),
            ),
            child: ListenableBuilder(
              listenable: _scrollController,
              // Built during layout so it reads this frame's placements.
              builder: (context, _) => LayoutBuilder(
                builder: (context, _) => _buildFloatingHeader(
                  state,
                  timeline: timeline,
                  column: column,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// The label of the turn at the viewport's top, floated over the list.
  Component _buildFloatingHeader(
    ChatState state, {
    required ConversationTimeline timeline,
    required ChatColumn column,
  }) {
    final floating = FloatingLabel.over(
      timeline,
      first: _scrollController.firstItemInView,
      placementOf: _scrollController.itemInView,
      selectedIndex: state.effectiveSelectedIndex,
      hanging: column.hanging,
    );
    if (floating is! FloatingLabelShown) return const SizedBox();
    final label = TimelineRow(
      column: column,
      role: floating.role,
      running: floating.running,
      highlight: RowHighlight.none,
      spanSelected: floating.spanSelected,
      lead: const SizedBox(height: 1),
    );
    final tappable = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _chatCubit.selectTimelineItem(floating.spanFirst),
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

  /// Every pinned tab keeps its slot; one the subject cannot show is a
  /// placeholder.
  List<TopBarTab> _inspectorTabs(ShellWorkspaceState workspace) => [
    for (final tab in _pinnedTabs)
      TopBarTab(
        id: tab.id,
        label: tab.label,
        placeholder: !workspace.pinnedIds.contains(tab.id),
      ),
  ];

  SplitContent _splitContent(
    ShellWorkspaceState workspace, {
    required int width,
  }) => SplitContent(
    geometry: splitGeometry(width: width, fraction: workspace.splitFraction),
    collapsed: !workspace.open,
    onToggle: _workspaceCubit.toggleOpen,
    inspectorTabs: _inspectorTabs(workspace),
    shellTabs: [
      for (final shell in workspace.shells)
        TopBarTab(id: shell.id, label: shell.title, closable: true),
    ],
    activeId: workspace.activeId,
    onSelect: _workspaceCubit.select,
    onClose: _workspaceCubit.closeTab,
    onNew: _workspaceCubit.openShell,
  );

  /// Chat, then the pinned tabs in their slots.
  ViewsContent _viewsContent(ShellWorkspaceState workspace) {
    final tabs = _inspectorTabs(workspace);
    final shown = tabs.indexWhere((tab) => tab.id == workspace.activeId);
    final activeIndex = workspace.open ? 1 + math.max<int>(0, shown) : 0;
    return ViewsContent(
      views: [
        const TopBarTab(
          id: ChatPage.chatViewLabel,
          label: ChatPage.chatViewLabel,
        ),
        ...tabs,
      ],
      activeIndex: activeIndex,
      onSelect: (index) => index == 0
          ? _workspaceCubit.focusChat()
          : _workspaceCubit.select(tabs[index - 1].id),
      onCycle: _workspaceCubit.cycleView,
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
    final rows = screenRowsOrder(
      sizeClass,
      zoneRows: state.subagents.isEmpty ? 0 : state.subagents.length + 1,
      queueRows: state.followUps.rowCount(sizeClass.height),
    ).fit(height);
    final focused = Provider.of<RouterContext>(context).focusFor(AppMode.chat);
    final chatPane = _buildChatPane(
      state,
      workspace,
      rows: rows,
      focused: focused,
      sizeClass: sizeClass,
    );
    return Container(
      color: theme.surfaceBase,
      child: InputListener(
        onInput: _onRawInput,
        child: InputActions(
          actions: _buildActions(state, workspace, split: split),
          child: SelectionInputHost(
            child: Builder(
              builder: (ctx) => Focusable(
                focused: focused,
                onKeyEvent: (event) {
                  if (workspace.keysInChat &&
                      SelectionInputHost.of(ctx).tryHandle(event)) {
                    return true;
                  }
                  return InputActions.dispatch(ctx, event);
                },
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (rows.shows(ScreenPart.topBar))
                      _buildTopBar(ctx, workspace, split: split, width: width),
                    Expanded(
                      child: split
                          ? SplitPane(
                              left: PaneDim(
                                dimmed: !workspace.chatFocused,
                                color: theme.chatDim,
                                child: chatPane,
                              ),
                              right: _workspacePane,
                              fraction: workspace.splitFraction,
                              collapsed: !workspace.open,
                              onResize: _workspaceCubit.splitDragged,
                              onResizeEnd: _workspaceCubit.splitDragEnded,
                            )
                          : workspace.open
                          ? _workspacePane
                          : chatPane,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The timeline, the input with the mascot beside it, and the zone.
  Component _buildChatPane(
    ChatState state,
    ShellWorkspaceState workspace, {
    required DropLayout<ScreenPart> rows,
    required bool focused,
    required SizeClass sizeClass,
  }) {
    final sidePadding = sizeClass.width.sidePadding.toDouble();
    Component padded(Component child) => Padding(
      padding: EdgeInsets.only(left: sidePadding),
      child: child,
    );
    final pane = ChatPane(
      rows: rows,
      timeline: (column) => _buildChatList(
        state,
        column: column,
        stoppable: _escStopsTurn(state, workspace),
      ),
      queue: (column) => FollowUpQueueView(
        state: state,
        column: column,
        rows: rows.extentOf(ScreenPart.queue) ?? 0,
      ),
      composer: (column, fit) => switch (state.composer) {
        RewindingComposer() => padded(const RewindHintRow()),
        ReadOnlyComposer() => const SizedBox.shrink(),
        WriteAccessPrompt(:final request) => padded(
          WriteAccessPromptRow(
            request: request,
            choice: state.writeAccessChoice,
            onAllow: _chatCubit.allowWriteAccess,
            onDeny: _chatCubit.denyWriteAccess,
          ),
        ),
        SandboxGate(:final readiness) => padded(
          SandboxGateRow(readiness: readiness),
        ),
        Composing() => ChatInputRow(
          textController: _textController,
          state: state,
          column: column,
          fit: fit,
          scrollController: _inputScrollController,
          languages: _languages,
          detector: _detector,
          onSubmitted: _sendMessage,
          onEnterZone: _chatCubit.enterSubagentZone,
          onRecallDraft: _chatCubit.recallDraft,
          focused: focused && workspace.keysInChat,
          rows: rows.extentOf(ScreenPart.input) ?? 0,
        ),
      },
      mascot: workspace.split && sizeClass.height == HeightClass.regular
          ? MascotStatusIndicator(key: _mascotKey, state: state)
          : null,
      zone: state.subagents.isEmpty
          ? null
          : SubagentZoneBar(
              state: state,
              rows:
                  (rows.extentOf(ScreenPart.zoneHeader) ?? 0) +
                  (rows.extentOf(ScreenPart.zone) ?? 0),
            ),
    );
    return MouseRegion(
      onEnter: (_) => _chatHovered = true,
      onExit: (_) => _chatHovered = false,
      child: pane,
    );
  }
}
