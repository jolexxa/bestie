import 'package:bestie_ui/bestie_ui.dart';
import 'package:nocterm/nocterm.dart';

/// An owner for a [SplitPane] under test: holds the split the way a page
/// does, so drags stick between frames.
class SplitHarness extends StatefulComponent {
  const SplitHarness({
    required this.left,
    required this.right,
    this.fraction,
    this.collapsed,
    this.onResizeEnd,
    this.minLeftWidth = chatMin,
    this.minRightWidth = workspaceMin,
    super.key,
  });

  final Component left;
  final Component right;
  final double? fraction;

  /// Toggled from the test, the way a page toggles the pane.
  final Collapsed? collapsed;

  final VoidCallback? onResizeEnd;
  final int minLeftWidth;
  final int minRightWidth;

  @override
  State<SplitHarness> createState() => _SplitHarnessState();
}

class _SplitHarnessState extends State<SplitHarness> {
  double? _fraction;

  @override
  void initState() {
    super.initState();
    _fraction = component.fraction;
  }

  @override
  Component build(BuildContext context) => AppTheme(
    data: appThemeDefault,
    child: TuiTheme(
      data: appThemeDefault.tui,
      child: ValueListenableBuilder(
        valueListenable: component.collapsed ?? Collapsed(value: false),
        builder: (context, collapsed, _) => SplitPane(
          left: component.left,
          right: component.right,
          fraction: _fraction,
          collapsed: collapsed,
          onResize: (fraction) => setState(() => _fraction = fraction),
          onResizeEnd: component.onResizeEnd,
          minLeftWidth: component.minLeftWidth,
          minRightWidth: component.minRightWidth,
        ),
      ),
    ),
  );
}

/// Whether the pane is collapsed, flipped from the test.
class Collapsed extends ChangeNotifier implements ValueListenable<bool> {
  Collapsed({required bool value}) : _value = value;

  bool _value;

  @override
  bool get value => _value;

  set value(bool next) {
    _value = next;
    notifyListeners();
  }
}
