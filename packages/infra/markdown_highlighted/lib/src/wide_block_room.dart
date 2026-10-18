import 'package:nocterm/nocterm.dart';

/// The cells a block too wide to reflow, such as display math, may spill
/// past each side of the view it sits in.
class WideBlockRoom extends InheritedComponent {
  /// Lets wide blocks under [child] spill [bleed] cells past each side.
  const WideBlockRoom({
    required this.bleed,
    required super.child,
    super.key,
  });

  /// Cells a wide block may spill past each side.
  final int bleed;

  /// The bleed in effect, or none where no room was given.
  static int of(BuildContext context) =>
      context.dependOnInheritedComponentOfExactType<WideBlockRoom>()?.bleed ??
      0;

  @override
  bool updateShouldNotify(WideBlockRoom oldComponent) =>
      bleed != oldComponent.bleed;
}
