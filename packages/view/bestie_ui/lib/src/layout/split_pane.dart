import 'dart:math' as math;

import 'package:bestie_ui/src/layout/layout_tokens.dart';
import 'package:bestie_ui/src/layout/pane_resize_handle.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// Two panes side by side, the boundary draggable via the left pane's
/// right-most column. The owner holds the split as a [fraction] of the
/// width, so it keeps its proportions when the terminal is resized, and
/// hides the right pane with [collapsed].
///
/// Requires a bounded width.
@view
class SplitPane extends StatelessComponent {
  const SplitPane({
    required this.left,
    required this.right,
    required this.fraction,
    required this.collapsed,
    required this.onResize,
    this.onResizeEnd,
    this.minLeftWidth = chatMin,
    this.minRightWidth = workspaceMin,
    super.key,
  });

  final Component left;
  final Component right;

  /// The left pane's share of the width, or null for the chat-first default.
  final double? fraction;

  final bool collapsed;

  /// Called with the new share as the boundary is dragged.
  final void Function(double fraction) onResize;

  /// Called once the drag ends, after the last [onResize].
  final VoidCallback? onResizeEnd;

  /// Columns the left pane keeps however far the boundary is dragged.
  final int minLeftWidth;

  /// Columns the right pane keeps however far the boundary is dragged.
  final int minRightWidth;

  /// Columns the left pane takes, handle included, of [total] at [fraction].
  static int leftWidth({
    required int total,
    required double? fraction,
    int minLeft = chatMin,
    int minRight = workspaceMin,
  }) {
    final maxLeft = total - minRight;
    if (maxLeft < minLeft) return (total / 2).round();
    final wanted = fraction == null
        ? total - workspaceWidth(total)
        : (fraction * total).round();
    return wanted.clamp(minLeft, maxLeft);
  }

  @override
  Component build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final total = math.max(1, constraints.maxWidth.floor());
      final width = collapsed
          ? total
          : leftWidth(
              total: total,
              fraction: fraction,
              minLeft: minLeftWidth,
              minRight: minRightWidth,
            );
      return Row(
        children: [
          SizedBox(
            width: width.toDouble(),
            child: PaneResizeHandle(
              enabled: !collapsed,
              onResize: (dragged) => onResize(
                leftWidth(
                      total: total,
                      fraction: dragged / total,
                      minLeft: minLeftWidth,
                      minRight: minRightWidth,
                    ) /
                    total,
              ),
              onResizeEnd: onResizeEnd,
              child: left,
            ),
          ),
          if (!collapsed) Expanded(child: right),
        ],
      );
    },
  );
}
