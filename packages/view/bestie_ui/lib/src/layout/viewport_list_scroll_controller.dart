import 'dart:math' as math;

import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// An [AutoScrollController] for a lazy list that can also answer questions
/// about what its viewport is showing, so a page can decide between moving
/// the viewport by a fraction and stepping onto a neighboring item.
@model
class ViewportListScrollController extends AutoScrollController {
  ViewportListScrollController({super.autoScrollThreshold});

  RenderListViewport? _viewport;
  int? _lazyItemCount;
  double? _width;
  int _measuredCount = 0;
  double _measuredHeight = 0;

  /// Pass null when the list supplies exact scroll metrics.
  void updateLazyItemCount(int? count) {
    if (count == null || count < _measuredCount) _measuredCount = 0;
    _lazyItemCount = count;
  }

  @override
  bool updateMetrics({
    required double minScrollExtent,
    required double maxScrollExtent,
    required double viewportDimension,
    AxisDirection? axisDirection,
    double? crossAxisExtent,
  }) {
    if (_width != crossAxisExtent) {
      _width = crossAxisExtent;
      _measuredCount = 0;
    }

    var maximum = maxScrollExtent;
    final count = _lazyItemCount;
    if (count != null && count > 0) {
      _measurePrefix();
      // Let auto-scroll seek the tail using the current window until it
      // reaches it. A short prefix can severely underestimate tall replies.
      if (_measuredCount > 0 &&
          (_measuredCount == count || !isAutoScrollEnabled)) {
        final height = (_measuredHeight * count / _measuredCount)
            .ceilToDouble();
        maximum = math.max(0, height - viewportDimension);
      }
    }

    return super.updateMetrics(
      minScrollExtent: minScrollExtent,
      maxScrollExtent: maximum,
      viewportDimension: viewportDimension,
      axisDirection: axisDirection,
      crossAxisExtent: crossAxisExtent,
    );
  }

  // The furthest item's bottom includes every preceding row. Keep that
  // measurement as earlier messages scroll through the cache. Once the
  // tail is measured, no part of the height needs extrapolation.
  void _measurePrefix() {
    _viewport?.visitChildren((child) {
      if (child.parentData
          case ListViewParentData(
            :final index?,
            :final layoutOffset?,
            :final extent?,
          )
          when index + 1 >= _measuredCount ||
              layoutOffset + extent > _measuredHeight) {
        _measuredCount = index + 1;
        _measuredHeight = layoutOffset + extent;
      }
    });
  }

  @override
  void attach(Object renderObject) {
    super.attach(renderObject);
    if (renderObject is RenderListViewport) _viewport = renderObject;
  }

  @override
  void detach(Object renderObject) {
    super.detach(renderObject);
    if (identical(_viewport, renderObject)) {
      _viewport = null;
      _measuredCount = 0;
    }
  }

  /// Lands on a whole row, since a terminal cannot draw between two.
  @override
  void jumpTo(double value) => super.jumpTo(value.roundToDouble());

  /// Moves the viewport by [fraction] of its height, stopping at the ends.
  void pageBy(double fraction, {required bool up}) {
    final distance = viewportDimension * fraction;
    scrollBy(up ? -distance : distance);
  }

  /// Whether item [index] is laid out with any part of it in the viewport.
  bool isItemVisible(int index) =>
      itemInView(index)?.showsIn(_viewportRows) ?? false;

  /// Whether item [index] is laid out with its first line in the viewport.
  bool isItemStartVisible(int index) =>
      itemInView(index)?.startsIn(_viewportRows) ?? false;

  /// Where item [index] sits against the viewport, or null when it isn't
  /// laid out.
  ItemInView? itemInView(int index) {
    for (final item in _laidOut) {
      if (item.index == index) return item;
    }
    return null;
  }

  /// The first item the viewport shows and where it sits, or null when it
  /// shows nothing.
  ItemInView? get firstItemInView {
    ItemInView? first;
    for (final item in _laidOut) {
      if (!item.showsIn(_viewportRows)) continue;
      if (first == null || item.index < first.index) first = item;
    }
    return first;
  }

  /// The lowest index among the visible items, or null when nothing is.
  int? get firstVisibleIndex => firstItemInView?.index;

  /// The highest index among the visible items, or null when nothing is.
  int? get lastVisibleIndex {
    int? last;
    for (final item in _laidOut) {
      if (!item.showsIn(_viewportRows)) continue;
      if (last == null || item.index > last) last = item.index;
    }
    return last;
  }

  int get _viewportRows => viewportDimension.toInt();

  /// Every item the list has laid out, against the viewport's top row.
  List<ItemInView> get _laidOut {
    final items = <ItemInView>[];
    _viewport?.visitChildren((child) {
      if (child.parentData case ListViewParentData(
        :final index?,
        :final layoutOffset?,
        :final extent?,
      ) when index >= 0) {
        final top = (layoutOffset - offset).round();
        items.add(
          ItemInView(index: index, top: top, bottom: top + extent.toInt()),
        );
      }
    });
    return items;
  }
}

/// Where an item sits against the viewport, in rows from its top row.
@model
final class ItemInView {
  const ItemInView({
    required this.index,
    required this.top,
    required this.bottom,
  });

  final int index;

  /// The item's first row; negative once it has scrolled past.
  final int top;

  /// One past the item's last row.
  final int bottom;

  /// Whether any row of the item falls in a viewport [rows] tall.
  bool showsIn(int rows) => top < rows && bottom > 0;

  /// Whether the item's first row falls in a viewport [rows] tall.
  bool startsIn(int rows) => top >= 0 && top < rows;
}
