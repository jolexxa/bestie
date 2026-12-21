import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// Gives a pane the keys on the initial press, before the tap completes.
@view
class PaneFocusRegion extends StatelessComponent {
  const PaneFocusRegion({
    required this.onPress,
    required this.child,
    super.key,
  });

  final VoidCallback? onPress;
  final Component child;

  @override
  Component build(BuildContext context) => MouseRegion(
    onHover: (event) {
      if (event.startsPress && event.button == MouseButton.left) {
        onPress?.call();
      }
    },
    child: child,
  );
}
