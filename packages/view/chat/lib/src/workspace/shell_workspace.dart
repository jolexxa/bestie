import 'package:bestie_chat_view/src/workspace/pane_focus_region.dart';
import 'package:bestie_chat_view/src/workspace/shell_header.dart';
import 'package:bestie_chat_view/src/workspace/shell_pane.dart';
import 'package:bestie_chat_view/src/workspace/state/shell_workspace_cubit.dart';
import 'package:bestie_chat_view/src/workspace/state/shell_workspace_input.dart';
import 'package:bestie_chat_view/src/workspace/state/shell_workspace_state.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:blocterm/blocterm.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

export 'package:bestie_chat_view/src/workspace/state/shell_workspace_data.dart'
    show detailsTabId, propertiesTabId;

/// One pinned tab the workspace hosts.
@model
final class WorkspacePinnedTab {
  const WorkspacePinnedTab({
    required this.id,
    required this.label,
    required this.child,
  });

  final String id;

  /// The tab's chip text in the top bar.
  final String label;

  final Component child;
}

/// The workspace's content: the active shell pane, or the active pinned tab,
/// dimmed while the chat has the keys. Its tabs live in the page's top bar.
@view
class ShellWorkspace extends StatelessComponent {
  const ShellWorkspace({
    required this.cubit,
    required this.pinnedTabs,
    required this.active,
    super.key,
  });

  /// The tab host's view model, owned and driven by whoever built it — the chat
  /// page.
  final ShellWorkspaceCubit cubit;

  /// Every pinned tab the host can show.
  final List<WorkspacePinnedTab> pinnedTabs;

  /// Whether this workspace's region owns the keyboard at all. The active
  /// shell tab only captures input while this is `true`.
  final bool active;

  @override
  Component build(BuildContext context) =>
      BlocProvider<ShellWorkspaceCubit>.value(
        value: cubit,
        child: _ShellWorkspaceView(
          pinnedTabs: pinnedTabs,
          active: active,
        ),
      );
}

class _ShellWorkspaceView extends StatefulComponent {
  const _ShellWorkspaceView({
    required this.pinnedTabs,
    required this.active,
  });

  final List<WorkspacePinnedTab> pinnedTabs;
  final bool active;

  @override
  State<_ShellWorkspaceView> createState() => _ShellWorkspaceViewState();
}

class _ShellWorkspaceViewState extends State<_ShellWorkspaceView> {
  late final ShellWorkspaceCubit _cubit = BlocProvider.of<ShellWorkspaceCubit>(
    context,
    listen: false,
  );

  /// Less the frame the pane draws around the grid.
  static const int _frame = 2;

  /// The grid a shell gets: the content area less the pane's frame and the
  /// header above it.
  void _reportPaneSize(
    ShellWorkspaceState state,
    BoxConstraints constraints, {
    required bool short,
  }) {
    final rows =
        constraints.maxHeight.toInt() - _frame - ShellHeader.rows(short: short);
    final cols = constraints.maxWidth.toInt() - _frame;
    if (rows == state.paneRows && cols == state.paneCols) return;
    _cubit.paneSized(rows: rows, cols: cols);
  }

  VoidCallback? _press(ClickRegion region) =>
      component.active ? () => _cubit.clickedAt(region) : null;

  Component _buildContent(ShellWorkspaceState state) {
    final session = state.activeSession;
    if (session != null) {
      return ShellPane(
        key: ValueKey(session.id),
        surface: session,
        summary: state.activeShell,
        focused: state.terminalFocused && component.active,
        lit: state.workspaceFocused,
        interactive: component.active,
        onHeaderPress: _press(ClickRegion.workspace),
        onTerminalPress: _press(ClickRegion.terminal),
        onToggleInput: _cubit.toggleTerminalInput,
      );
    }
    return PaneFocusRegion(
      onPress: _press(ClickRegion.workspace),
      child: _pinnedContent(state.activeId),
    );
  }

  /// The pinned tab shown when no shell is up.
  Component _pinnedContent(String activeId) {
    for (final tab in component.pinnedTabs) {
      if (tab.id == activeId) return tab.child;
    }
    return component.pinnedTabs.isEmpty
        ? const SizedBox.shrink()
        : component.pinnedTabs.first.child;
  }

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    final short = SizeClass.of(context).height == HeightClass.short;
    return BlocBuilder<ShellWorkspaceCubit, ShellWorkspaceState>(
      bloc: _cubit,
      builder: (context, state) => PaneDim(
        dimmed: state.split && !state.workspaceLit,
        color: theme.workspaceDim,
        child: LayoutBuilder(
          builder: (context, constraints) {
            _reportPaneSize(state, constraints, short: short);
            return _buildContent(state);
          },
        ),
      ),
    );
  }
}
