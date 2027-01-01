import 'package:bestie_ui/bestie_ui.dart';
import 'package:nocterm/nocterm.dart';

/// An owner for a [SplitPane] under test: holds the split the way a page
/// does, so drags stick between frames.
class SplitHarness extends StatefulComponent {
  const SplitHarness({
    required this.left,
    required this.right,
    this.fraction,
    this.onResizeEnd,
    this.minLeftWidth = chatMin,
    this.minRightWidth = workspaceMin,
    super.key,
  });

  final Component left;
  final Component right;
  final double? fraction;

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
      child: SplitPane(
        left: component.left,
        right: component.right,
        fraction: _fraction,
        onResize: (fraction) => setState(() => _fraction = fraction),
        onResizeEnd: component.onResizeEnd,
        minLeftWidth: component.minLeftWidth,
        minRightWidth: component.minRightWidth,
      ),
    ),
  );
}
