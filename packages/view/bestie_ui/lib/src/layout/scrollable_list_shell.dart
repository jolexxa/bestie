import 'package:bestie_ui/src/layout/scrollable_shell.dart';
import 'package:bestie_ui/src/layout/viewport_list_scroll_controller.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// A scrolling list wearing the standard scrolling-pane chrome.
@view
class ScrollableListShell extends StatelessComponent {
  const ScrollableListShell({
    required this.controller,
    required this.itemCount,
    required this.itemBuilder,
    this.lazy = false,
    this.cacheExtent = 0,
    this.background,
    this.trackColor,
    this.thumbColor,
    this.enableSelection = false,
    this.onSelectionCompleted,
    this.showRailWhenEmpty = true,
    super.key,
  });

  final ScrollController controller;
  final int itemCount;
  final Component Function(BuildContext, int) itemBuilder;

  /// Builds only rows near the viewport when true.
  final bool lazy;

  final int cacheExtent;

  /// The ground the list scrolls on; the app background when null.
  final Color? background;

  final Color? trackColor;
  final Color? thumbColor;
  final bool enableSelection;
  final void Function(String)? onSelectionCompleted;
  final bool showRailWhenEmpty;

  @override
  Component build(BuildContext context) {
    if (controller case final ViewportListScrollController viewport) {
      viewport.updateLazyItemCount(lazy ? itemCount : null);
    }
    return ScrollableShell(
      controller: controller,
      background: background,
      trackColor: trackColor,
      thumbColor: thumbColor,
      enableSelection: enableSelection,
      onSelectionCompleted: onSelectionCompleted,
      showRailWhenEmpty: showRailWhenEmpty,
      child: ListView.builder(
        lazy: lazy,
        cacheExtent: cacheExtent.toDouble(),
        controller: controller,
        itemCount: itemCount,
        itemBuilder: itemBuilder,
      ),
    );
  }
}
