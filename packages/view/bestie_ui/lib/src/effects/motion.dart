import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// Whether live indicators move. A still scope holds each one on its first
/// frame, so a capture of the screen reads the same every time.
@view
class Motion extends InheritedComponent {
  const Motion({required this.still, required super.child, super.key});

  final bool still;

  /// Defaults to moving when no scope is above.
  static bool isStill(BuildContext context) =>
      context.dependOnInheritedComponentOfExactType<Motion>()?.still ?? false;

  @override
  bool updateShouldNotify(Motion oldComponent) => still != oldComponent.still;
}
