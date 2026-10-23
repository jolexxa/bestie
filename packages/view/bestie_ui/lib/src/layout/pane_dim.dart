import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// Sets a pane back while another has the keys: [color] blended over every
/// cell while [dimmed]. The tint stays in the tree at full transparency
/// otherwise, so lighting a pane never reparents what it holds.
@view
class PaneDim extends StatelessComponent {
  const PaneDim({
    required this.dimmed,
    required this.color,
    required this.child,
    super.key,
  });

  final bool dimmed;

  /// The pane's ground at the dimming alpha, so every cell sinks toward it.
  final Color color;

  final Component child;

  @override
  Component build(BuildContext context) =>
      Tint(color: dimmed ? color : color.withAlpha(0), child: child);
}
