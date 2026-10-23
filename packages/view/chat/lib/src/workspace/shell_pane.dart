import 'dart:async';
import 'dart:math' as math;

import 'package:bestie_chat_view/src/workspace/interactive_terminal_view.dart';
import 'package:bestie_chat_view/src/workspace/shell_header.dart';
import 'package:bestie_chat_view/src/workspace/state/shell_pane_cubit.dart';
import 'package:bestie_chat_view/src/workspace/state/shell_pane_state.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:blocterm/blocterm.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';
import 'package:platform_repository/platform_repository.dart';
import 'package:shell_repository/shell_repository.dart';
import 'package:terminal_screen/terminal_screen.dart' as ts;

/// Draws a [TerminalSurface], framed by a box that highlights while the pane
/// holds the keyboard, under a [ShellHeader] when it has a [summary].
/// Read-only ([interactive] `false`) ignores [focused]; interactive forwards
/// keystrokes while [focused]. Holds no lifecycle over it.
@view
class ShellPane extends StatefulComponent {
  const ShellPane({
    required this.surface,
    this.summary,
    this.focused = false,
    this.lit = false,
    this.interactive = true,
    this.onHoverChanged,
    this.onToggleInput,
    super.key,
  }) : windowRows = null;

  /// The last [rows] of [surface], unframed and read-only, as tall as the
  /// cursor has reached.
  const ShellPane.window({
    required this.surface,
    required int rows,
    super.key,
  }) : windowRows = rows,
       summary = null,
       focused = false,
       lit = false,
       interactive = false,
       onHoverChanged = null,
       onToggleInput = null;

  /// What to render and, when [interactive], write to.
  final TerminalSurface surface;

  /// Rows a window shows, or null for a pane that fills its box.
  final int? windowRows;

  /// The shell the header describes. None draws no header.
  final ShellSessionSummary? summary;

  /// Whether this pane owns the keyboard right now.
  final bool focused;

  /// Whether the header lights: the workspace has the keys.
  final bool lit;

  /// `false` renders a read-only viewer with no input routing at all.
  final bool interactive;

  /// Reports the mouse entering or leaving the terminal's box.
  final void Function({required bool hovered})? onHoverChanged;

  /// Ctrl+] while [focused].
  final VoidCallback? onToggleInput;

  @override
  State<ShellPane> createState() => _ShellPaneState();
}

class _ShellPaneState extends State<ShellPane> {
  late final ShellPaneCubit _cubit = ShellPaneCubit(
    logic: ShellPaneLogic(surface: component.surface),
  );

  final GlobalKey _gridKey = GlobalKey();

  bool _hovered = false;

  @override
  void dispose() {
    if (_hovered) component.onHoverChanged?.call(hovered: false);
    unawaited(_cubit.close());
    super.dispose();
  }

  void _copyToClipboard(BuildContext context, String text) {
    if (text.isEmpty) return;
    unawaited(
      RepositoryProvider.of<OSPlatformRepository>(
        context,
      ).copyToClipboard(text),
    );
  }

  void _setHovered({required bool value}) {
    if (!mounted) return;
    _hovered = value;
    component.onHoverChanged?.call(hovered: value);
  }

  void _toggleInput() => component.onToggleInput?.call();

  /// The frame is the one border the chat keeps: it says where keystrokes go.
  /// Always drawn so focus never reflows the child; unfocused it paints in the
  /// terminal's ground. A read-only terminal has no frame and is set in by
  /// [insetPadding] instead, so its text lines up with the cell a frame
  /// would leave.
  Component _framed(BuildContext context, Component child) {
    final appTheme = AppTheme.of(context);
    return MouseRegion(
      onEnter: (_) => _setHovered(value: true),
      onExit: (_) => _setHovered(value: false),
      child: component.interactive
          ? Container(
              decoration: BoxDecoration(
                border: BoxBorder.all(
                  color: component.focused
                      ? appTheme.borderFocus
                      : appTheme.surfaceSunken,
                ),
              ),
              child: child,
            )
          : Container(
              color: appTheme.surfaceBase,
              padding: EdgeInsets.symmetric(
                horizontal: insetPadding.toDouble(),
              ),
              child: child,
            ),
    );
  }

  void _resize({required int rows, required int cols}) =>
      _cubit.resize(rows: rows, cols: cols);

  Component _surface(BuildContext context, ShellPaneReady state) {
    if (!component.interactive) {
      return TerminalView(
        screen: state.screen,
        showCursor: state.showCursor,
        onResize: _resize,
        onSelectionCompleted: (text) => _copyToClipboard(context, text),
      );
    }
    return InteractiveTerminalView(
      screen: state.screen,
      focused: component.focused,
      gridKey: _gridKey,
      cubit: _cubit,
      onToggleInput: _toggleInput,
      onSelectionCompleted: (text) => _copyToClipboard(context, text),
    );
  }

  /// The last [rows] of the live screen, up to the cursor's row, the shell
  /// fitted to the window's width so its output reflows to fill it.
  Component _window(BuildContext context, ShellPaneReady state, int rows) {
    final theme = AppTheme.of(context);
    final screen = state.screen;
    final cursorRow = screen.cursor.row;
    return LayoutBuilder(
      builder: (context, constraints) {
        _fitWidth(screen, constraints.maxWidth.toInt());
        return SizedBox(
          height: math.min(rows, cursorRow + 1).toDouble(),
          child: TerminalGrid(
            screen: screen,
            showCursor: state.showCursor,
            firstRow: math.max(0, cursorRow + 1 - rows),
            foreground: theme.text,
            background: theme.surfaceSunken,
          ),
        );
      },
    );
  }

  /// Resizes the shell to [cols] after this frame, keeping its rows.
  void _fitWidth(ts.Screen screen, int cols) {
    if (cols <= 0 || cols == screen.cols) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) _cubit.resize(rows: screen.rows, cols: cols);
    });
  }

  Component _terminal(BuildContext context) {
    final theme = AppTheme.of(context);
    final window = component.windowRows;
    if (window != null) {
      return BlocBuilder<ShellPaneCubit, ShellPaneState>(
        bloc: _cubit,
        builder: (context, state) => switch (state) {
          ShellPaneSpawning() => Text(
            'Starting…',
            style: TextStyle(color: theme.textMuted),
          ),
          final ShellPaneReady ready => _window(context, ready, window),
        },
      );
    }
    return BlocBuilder<ShellPaneCubit, ShellPaneState>(
      bloc: _cubit,
      builder: (context, state) => _framed(
        context,
        switch (state) {
          ShellPaneSpawning() => Center(
            child: Text('Starting…', style: TextStyle(color: theme.textMuted)),
          ),
          final ShellPaneReady ready => _surface(context, ready),
        },
      ),
    );
  }

  @override
  Component build(BuildContext context) {
    final summary = component.summary;
    if (summary == null) return _terminal(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ShellHeader(summary: summary, lit: component.lit),
        Expanded(child: _terminal(context)),
      ],
    );
  }
}
