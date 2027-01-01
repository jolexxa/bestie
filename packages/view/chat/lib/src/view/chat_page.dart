import 'dart:async';
import 'dart:math' as math;

import 'package:agents_use_case/agents_use_case.dart';
import 'package:app_use_case/app_use_case.dart';
import 'package:best_text/best_text.dart';
import 'package:bestie_chat_view/src/state/agents_zone/models/zone_escape.dart';
import 'package:bestie_chat_view/src/state/chat_cubit.dart';
import 'package:bestie_chat_view/src/state/chat_logic.dart';
import 'package:bestie_chat_view/src/state/chat_output.dart'
    show
        ChatOutput,
        ComposerFocusRequested,
        CursorMoved,
        DraftRecalled,
        DraftSelected,
        DraftsRetained,
        ItemClicked,
        MessageAccepted,
        StateUpdated,
        TimelinePageScrolled,
        TurnErrorLog;
import 'package:bestie_chat_view/src/state/composer_mode.dart';
import 'package:bestie_chat_view/src/state/inspector/inspector_logic.dart';
import 'package:bestie_chat_view/src/state/models/escape_stop.dart';
import 'package:bestie_chat_view/src/state/selection/selection_position.dart';
import 'package:bestie_chat_view/src/view/components/components.dart';
import 'package:bestie_chat_view/src/view/components/floating_label.dart';
import 'package:bestie_chat_view/src/view/components/speaker_scope.dart';
import 'package:bestie_chat_view/src/view/details/item_details.dart'
    show DetailsTab, DetailsView;
import 'package:bestie_chat_view/src/view/details/item_details_mapping.dart';
import 'package:bestie_chat_view/src/view/inspector/inspector_pane.dart';
import 'package:bestie_chat_view/src/workspace/pane_focus_region.dart';
import 'package:bestie_chat_view/src/workspace/shell_workspace.dart';
import 'package:bestie_chat_view/src/workspace/state/shell_workspace_cubit.dart';
import 'package:bestie_chat_view/src/workspace/state/shell_workspace_input.dart'
    show ClickRegion;
import 'package:bestie_chat_view/src/workspace/state/shell_workspace_state.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:blocterm/blocterm.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:markdown_highlighted/markdown_highlighted.dart';
import 'package:nocterm/nocterm.dart' hide MarkdownStyleSheet, MarkdownText;
import 'package:pl_detection/pl_detection.dart';
import 'package:platform_repository/platform_repository.dart';
import 'package:provider_use_case/provider_use_case.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';
import 'package:shell_use_case/shell_use_case.dart';
import 'package:tools_use_case/tools_use_case.dart';
import 'package:val_highlight/languages/all.dart';
import 'package:val_highlight/val_highlight.dart';

/// Wires a [ChatCubit] for the surrounding [BuildContext].
///
/// Reads [AgentsUseCase] and friends from the ambient `RepositoryProvider`s.
/// Schedules initialization via microtask so
/// the cubit can be provided to the widget tree before the first
/// input fires.
ChatCubit _createChatCubit(BuildContext context) {
  final useCase = RepositoryProvider.of<AgentsUseCase>(context);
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

/// The word an Esc hint gives for what it stops.
extension EscapeStopHint on EscapeStop {
  String? get hint => switch (this) {
    StopsJobs() => 'Stop jobs',
    StopsSubagents() => 'Stop agents',
    PassesEscape() => null,
  };
}

/// Whether the workspace fits beside the chat at [width].
bool splitAt(WidthClass width) => width == WidthClass.m;

/// Align the brand and tab strip with their panes.
TopBarGeometry splitGeometry({required int width, required double? fraction}) {
  final leftWidth = SplitPane.leftWidth(total: width, fraction: fraction);
  return TopBarGeometry(
    contentLeft: WidthClass.m.sidePadding,
    workspaceLeft: leftWidth + insetPadding,
  );
}

/// Holds tab selection and layout while a different conversation is mounted.
@view
class ShellWorkspaceScope extends StatelessComponent {
  const ShellWorkspaceScope({required this.child, super.key});

  final Component child;

  @override
  Component build(BuildContext context) =>
      BlocProvider<ShellWorkspaceCubit>.create(
        create: (context) => ShellWorkspaceCubit(
          logic: ShellWorkspaceLogic(
            shell: RepositoryProvider.of<WorkspaceShellUseCase>(context),
            app: RepositoryProvider.of<AppUseCase>(context),
            split: splitAt(SizeClass.of(context).width),
          ),
        ),
        child: child,
      );
}

@view
class ChatPageView extends StatelessComponent {
  const ChatPageView({super.key});

  @override
  Component build(BuildContext context) {
    return const BlocProvider<ChatCubit>.create(
      create: _createChatCubit,
      child: ChatPage(),
    );
  }
}

@view
class ChatPage extends StatefulComponent {
  const ChatPage({super.key});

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
  final _drafts = <AgentSessionId, EditorController>{};

  EditorController get _textController => _drafts.putIfAbsent(
    _chatCubit.state.viewedSessionId,
    EditorController.new,
  );
  final _approvalScroll = ScrollController();
  final ScrollController _inputScrollController = ScrollController();
  final LanguageRegistry _languages = allLanguagesRegistry();
  final Detector _detector = Detector(detectableLanguages);

  // Stable across swaps.
  final GlobalKey _mascotKey = GlobalKey();

  late final ChatCubit _chatCubit;

  late final ShellWorkspaceCubit _workspaceCubit;

  /// The page's subscription to the chat's outputs, for the signals it has to
  /// act on: clearing the input, scrolling to the cursor, showing a banner.
  late final StreamSubscription<ChatOutput> _chatOutputs;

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
    _workspaceCubit = BlocProvider.of<ShellWorkspaceCubit>(
      context,
      listen: false,
    );
    _chatCubit = BlocProvider.of<ChatCubit>(context, listen: false);
    _chatOutputs = _chatCubit.outputsOf<ChatOutput>().listen(_onChatOutput);
    _applyDraft(_chatCubit.state.draft);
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
      case ComposerFocusRequested():
        _workspaceCubit.focusChat();
        _syncPinnedTabs();
      case MessageAccepted(:final id, :final revision):
        final editor = _drafts[id];
        if (editor == null || editor.version != revision) return;
        if (id == primaryAgentSessionId) {
          if (_activeDraft == null) _restoreInput(editor);
        } else {
          editor.clear();
        }
      case DraftRecalled(:final id, :final text):
        final editor = _drafts[id];
        if (editor != null && editor.text.isEmpty) editor.text = text;
      case DraftsRetained(:final ids):
        _drafts.removeWhere((id, editor) {
          if (ids.contains(id)) return false;
          editor.dispose();
          return true;
        });
      case DraftSelected(:final draft, :final submittedRevision):
        _applyDraft(draft, submittedRevision: submittedRevision);
        _syncPinnedTabs();
      case ItemClicked():
        _onItemClicked();
      case CursorMoved(:final position):
        _syncPinnedTabs();
        _onCursorMoved(position);
      case TimelinePageScrolled(:final up):
        _scrollController.pageBy(_pageFraction, up: up);
      case StateUpdated() || TurnErrorLog():
        break;
    }
  }

  @override
  void dispose() {
    unawaited(_chatOutputs.cancel());
    for (final editor in _drafts.values) {
      editor.dispose();
    }
    _inputScrollController.dispose();
    _approvalScroll.dispose();
    _scrollController.dispose();
    _threadController.dispose();
    _detailsController.dispose();
    super.dispose();
  }

  /// Picking a message is a request to read it, so the pinned area comes
  /// forward — even when a shell tab was covering it — on its sticky tab.
  void _onItemClicked() {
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

  String? _activeDraft;
  final _savedInputs = <EditorDocument>[];

  void _applyDraft(ComposerDraft? draft, {int? submittedRevision}) {
    if (_activeDraft == draft?.id) return;
    final editor = _drafts.putIfAbsent(
      primaryAgentSessionId,
      EditorController.new,
    );
    final previous = _activeDraft;
    _activeDraft = draft?.id;
    if (draft != null) {
      if (previous == null && editor.text.isNotEmpty) {
        _savedInputs.add(editor.document);
      }
      editor.text = draft.text;
    } else if (submittedRevision == null ||
        editor.version == submittedRevision ||
        editor.text.isEmpty) {
      _restoreInput(editor);
    }
  }

  void _restoreInput(EditorController editor) {
    if (_savedInputs.isEmpty) return editor.clear();
    final saved = _savedInputs.removeLast();
    editor
      ..text = saved.text
      ..selection = saved.selection;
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

  /// A click that hands the chat the keys back only does that.
  void _pickRow(int index) {
    if (_workspaceCubit.state.pressFocusedChat) return;
    _chatCubit.selectTimelineItem(index);
  }

  void _sendMessage() {
    final editor = _textController;
    _chatCubit.submit(
      editor.text,
      revision: editor.version,
      draftId: _chatCubit.state.viewedSessionId == primaryAgentSessionId
          ? _activeDraft
          : null,
    );
  }

  static const double _pageFraction = 0.25;

  /// Steps the cursor onto the neighboring message when that message starts
  /// on screen; otherwise scrolls a quarter viewport, which is how a message
  /// taller than the viewport gets read. A cursor that drifted off screen
  /// first snaps back onto the visible edge.
  void _page(ChatState state, {required bool up}) => _chatCubit.pageTimeline(
    up: up,
    landing: _scrollController
        .pageMove(
          selected: state.effectiveSelectedIndex,
          count: state.timelineItems.length,
          up: up,
        )
        .landing,
  );

  void _pageItem({required bool up}) {
    final rows = _detailsController.viewportDimension * _pageFraction;
    _detailsController.scrollBy(up ? -rows : rows);
  }

  /// Offers the item before or after the selection, so it is in place once
  /// the inspector steps aside.
  void _step(ChatState state, {required bool up}) => _chatCubit.pageTimeline(
    up: up,
    landing: (state.effectiveSelectedIndex + (up ? -1 : 1)).clamp(
      0,
      state.timelineItems.length - 1,
    ),
  );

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
      // ── The approval prompt, wherever the keys are ──
      if (composer is ApprovalPrompt) ...[
        KeyAction(
          label: composer.request is CommandApproval ? 'Allow once' : 'Allow',
          key: LogicalKey.keyY,
          index: 0,
          onActivate: () {
            if (composer.request is! CommandApproval ||
                _approvalScroll.viewportDimension > 0) {
              _chatCubit.allowApproval(composer.request.id);
            }
          },
        ),
        KeyAction(
          label: 'Deny',
          key: LogicalKey.keyN,
          index: 1,
          onActivate: () => _chatCubit.denyApproval(composer.request.id),
        ),
        KeyAction(
          label: 'Switch',
          key: LogicalKey.tab,
          index: 2,
          onActivate: _chatCubit.toggleApprovalChoice,
        ),
        KeyAction(
          label: 'Switch',
          key: LogicalKey.arrowLeft,
          visible: false,
          onActivate: _chatCubit.toggleApprovalChoice,
        ),
        KeyAction(
          label: 'Switch',
          key: LogicalKey.arrowRight,
          visible: false,
          onActivate: _chatCubit.toggleApprovalChoice,
        ),
        KeyAction(
          label: 'Confirm',
          key: LogicalKey.enter,
          index: 3,
          onActivate: () {
            if (!state.approvalChoice.allows ||
                composer.request is! CommandApproval ||
                _approvalScroll.viewportDimension > 0) {
              _chatCubit.confirmApproval(composer.request.id);
            }
          },
        ),
        KeyAction(
          label: 'Review',
          key: LogicalKey.arrowUp,
          visible: false,
          onActivate: _approvalScroll.scrollUp,
        ),
        KeyAction(
          label: 'Review',
          key: LogicalKey.arrowDown,
          visible: false,
          onActivate: _approvalScroll.scrollDown,
        ),
      ],
      if (workspace.keysInWorkspace)
        ..._workspaceActions(state, workspace, split: split)
      else
        ..._chatActions(state, workspace),
      // The approval prompt's Tab wins while it is up.
      if (composer is! ApprovalPrompt)
        for (final shift in [false, true])
          KeyAction(
            label: 'Focus',
            key: LogicalKey.tab,
            shift: shift,
            visible: false,
            onActivate: _workspaceCubit.toggleFocus,
          ),
      KeyAction(
        label: 'Next tab',
        key: LogicalKey.keyT,
        ctrl: true,
        visible: false,
        onActivate: _workspaceCubit.nextTab,
      ),
      if (split) ...[
        KeyAction(
          label: 'New shell',
          key: LogicalKey.keyN,
          ctrl: true,
          visible: false,
          onActivate: _workspaceCubit.openShell,
        ),
        KeyAction(
          label: 'Close shell',
          key: LogicalKey.keyW,
          ctrl: true,
          visible: false,
          onActivate: _workspaceCubit.closeShownShell,
        ),
      ],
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
    ShellWorkspaceState workspace,
  ) {
    final composer = state.composer;
    return [
      if (!state.loading && composer is Composing)
        KeyAction(
          label: 'Send',
          key: LogicalKey.enter,
          index: 0,
          onActivate: _sendMessage,
          visible: false,
        ),
      ..._pageActions(state, label: 'Page', move: _page),
      // The zone may own a stop action before the viewed turn. A bare Esc
      // past that goes to the chat, where it stops the viewed agent's jobs,
      // else the subagents it started, and, pressed twice, rewinds.
      if (_escStopsTurn(state, workspace))
        KeyAction(
          label: 'Stop',
          key: LogicalKey.escape,
          index: 0,
          onActivate: _chatCubit.cancel,
        )
      else if (state.escapeStop.hint case final hint?)
        KeyAction(
          label: hint,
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
        label: 'Effort',
        key: LogicalKey.keyE,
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
          key: LogicalKey.pageDown,
          index: 0,
          onActivate: () => _chatCubit.inspectorMove(1),
        ),
        KeyAction(
          label: 'Card',
          key: LogicalKey.pageUp,
          visible: false,
          onActivate: () => _chatCubit.inspectorMove(-1),
        ),
        KeyAction(
          label: 'Open',
          key: LogicalKey.enter,
          index: 1,
          onActivate: _chatCubit.inspectorActivate,
        ),
        KeyAction(
          label: 'Follow',
          key: LogicalKey.end,
          visible: false,
          onActivate: _chatCubit.inspectorResumeFollowing,
        ),
      ],
      if (onPinned && inspector is ItemViewState) ...[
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
        ] else
          ..._pageActions(state, label: 'Item', move: _step),
      ],
      KeyAction(
        label: climbs ? 'Back' : 'Chat',
        key: LogicalKey.escape,
        index: 2,
        onActivate: climbs
            ? _chatCubit.inspectorBack
            : _workspaceCubit.focusChat,
      ),
    ];
  }

  /// Whether Esc stops the viewed turn: the keys in the chat and nothing
  /// the zone would stop first.
  bool _escStopsTurn(ChatState state, ShellWorkspaceState workspace) =>
      state.generating &&
      state.capabilities.canInterrupt &&
      state.zone.escape is NothingToStop &&
      workspace.keysInChat;

  Component _buildChatList(
    ChatState state, {
    required ChatColumn column,
    VoidCallback? onStop,
  }) {
    final timeline = state.timeline;
    final items = timeline.items;
    final selectedIndex = state.effectiveSelectedIndex;
    final itemCount = items.isEmpty ? 1 : items.length;
    final theme = AppTheme.of(context);

    final list = ScrollableListShell(
      controller: _scrollController,
      lazy: true,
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
          onTap: clickable ? () => _pickRow(index) : null,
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
              onStop: onStop,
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
      onTap: () => _pickRow(floating.spanFirst),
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
    VoidCallback? onStop,
  }) => switch (item) {
    CompactionMarkerTimelineItem() => CompactionMarkerView(
      item,
      selected: selected,
    ),
    BackgroundJobTimelineItem(:final id) ||
    JobReportTimelineItem(:final id) ||
    AgentMessageTimelineItem(:final id) ||
    ToolActivityTimelineItem(:final id) => ActivityStubItemView(
      item,
      selected: selected,
      onStop: onStop,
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
      snippet: switch (item.imageStage) {
        ImageStage.queued => 'Waiting for the image encoder…',
        ImageStage.encoding => 'Encoding image…',
        null => running ? state.reasoningSnippet : null,
      },
      prefillFraction: item.prefillFraction,
      onStop: onStop,
    ),
    ToolCallDraftTimelineItem(:final id) => ToolCallDraftItemView(
      item,
      onStop: onStop,
      key: ValueKey(id),
    ),
    MessageTimelineItem(:final id, reasoning: final reasoning?) => ReasoningRow(
      key: ValueKey('$id#reasoning'),
      stat: reasoning.stat,
      running: false,
    ),
    MessageTimelineItem() || NoticeTimelineItem() => null,
  };

  /// The block of a timeline row: a message's text or a notice. A message
  /// that is only a thought is its thought row alone.
  Component? _bodyOf(TimelineItem item) => switch (item) {
    MessageTimelineItem(reasoning: _?, text: '') => null,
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
    final router = Provider.of<RouterContext>(context);
    return BlocBuilder<ShellWorkspaceCubit, ShellWorkspaceState>(
      bloc: _workspaceCubit,
      builder: (context, workspace) => BlocBuilder<ChatCubit, ChatState>(
        builder: (context, state) => LayoutBuilder(
          builder: (context, constraints) => _buildPage(
            context,
            state,
            workspace,
            router: router,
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
    required RouterContext router,
    required int width,
    required int height,
  }) {
    final theme = AppTheme.of(context);
    final sizeClass = SizeClass.of(context);
    final split = splitAt(sizeClass.width);
    final topBar = split
        ? _splitContent(workspace, width: width)
        : _viewsContent(workspace);
    final rows = screenRowsOrder(
      sizeClass,
      topBar: topBar.rowsAt(width),
      zoneRows: state.zone.shown ? state.zone.rows : 0,
      queueRows: state.followUps.rowCount(sizeClass.height),
    ).fit(height);
    final focused = router.focusFor(AppMode.chat);
    final chatPane = _buildChatPane(
      state,
      workspace,
      rows: rows,
      focused: focused,
      sizeClass: sizeClass,
    );
    return Container(
      color: theme.surfaceBase,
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
              child: SpeakerScope(
                name: state.viewedName,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (rows.extentOf(ScreenPart.topBar) case final topBarRows?)
                      TopBar(
                        content: topBar,
                        rows: topBarRows,
                        onConfig: router.toggleConfig,
                      ),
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
      timeline: (column) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _buildChatList(
              state,
              column: column,
              onStop: _escStopsTurn(state, workspace)
                  ? _chatCubit.cancel
                  : null,
            ),
          ),
          if (state.sandboxSetup case final setup?)
            SandboxSetupRow(
              column: column,
              readiness: setup,
              onAnswer: _chatCubit.answerSandboxSetup,
            ),
        ],
      ),
      queue: (column) => FollowUpQueueView(
        state: state,
        column: column,
        rows: rows.extentOf(ScreenPart.queue) ?? 0,
      ),
      composer: (column, fit) => switch (state.composer) {
        RewindingComposer(confirmation: final impact?) => padded(
          RewindWarning(
            impact: impact,
            onConfirm: _chatCubit.confirmRewind,
            onCancel: _chatCubit.cancelRewind,
          ),
        ),
        RewindingComposer() => padded(const RewindHintRow()),
        ReadOnlyComposer() => const SizedBox.shrink(),
        ApprovalPrompt(:final request) => padded(
          ApprovalPromptRow(
            key: ValueKey(request.id),
            controller: _approvalScroll,
            request: request,
            choice: state.approvalChoice,
            onAllow: () => _chatCubit.allowApproval(request.id),
            onDeny: () => _chatCubit.denyApproval(request.id),
          ),
        ),
        Composing() => ChatInputRow(
          key: ValueKey(state.viewedSessionId),
          textController: _textController,
          state: state,
          column: column,
          fit: fit,
          scrollController: _inputScrollController,
          languages: _languages,
          detector: _detector,
          onSubmitted: _sendMessage,
          onEnterZone: _chatCubit.enterAgentsZone,
          onRecallDraft: _chatCubit.recallDraft,
          focused: focused && workspace.keysInChat,
          rows: rows.extentOf(ScreenPart.input) ?? 0,
        ),
      },
      mascot: workspace.split && sizeClass.height == HeightClass.regular
          ? MascotStatusIndicator(key: _mascotKey, state: state)
          : null,
      zone: !state.zone.shown
          ? null
          : (fit) => AgentsZoneView(
              state: state,
              fit: fit,
              rows:
                  (rows.extentOf(ScreenPart.zoneHeader) ?? 0) +
                  (rows.extentOf(ScreenPart.zone) ?? 0),
            ),
    );
    return PaneFocusRegion(
      onPress: focused
          ? () => _workspaceCubit.clickedAt(ClickRegion.chat)
          : null,
      child: pane,
    );
  }
}
