import 'package:bestie_ui/src/layout/viewport_list_scroll_controller.dart';
import 'package:intentions/intentions.dart';

/// Where a page key sends a selection through a list.
@model
sealed class PageMove {
  const PageMove();

  /// The row the selection lands on, or null when the viewport scrolls
  /// instead.
  int? get landing => null;
}

/// The selection had drifted off screen: it snaps back onto the visible
/// edge at [index].
@model
final class SnapToEdge extends PageMove {
  const SnapToEdge(this.index);

  final int index;

  @override
  int get landing => index;
}

/// The neighbor at [index] starts on screen, so the selection steps onto it.
@model
final class StepTo extends PageMove {
  const StepTo(this.index);

  final int index;

  @override
  int get landing => index;
}

/// The neighbor is off screen or does not exist: the viewport scrolls, which
/// is how an item taller than the viewport gets read.
@model
final class ScrollPage extends PageMove {
  const ScrollPage();
}

/// The list shows nothing to move to.
@model
final class NoMove extends PageMove {
  const NoMove();
}

/// The paging rule a list of selectable items shares: step onto a neighbor
/// that starts on screen, otherwise scroll.
extension ViewportPaging on ViewportListScrollController {
  /// Where PgUp ([up]) or PgDn sends the selection at [selected] among
  /// [count] items.
  PageMove pageMove({
    required int selected,
    required int count,
    required bool up,
  }) {
    if (!isItemVisible(selected)) {
      final edge = up ? firstVisibleIndex : lastVisibleIndex;
      return edge == null ? const NoMove() : SnapToEdge(edge);
    }
    final neighbor = up ? selected - 1 : selected + 1;
    final neighborExists = neighbor >= 0 && neighbor < count;
    if (neighborExists && isItemStartVisible(neighbor)) return StepTo(neighbor);
    return const ScrollPage();
  }
}
