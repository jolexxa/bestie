import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// Whether the subtree below sits under something drawn over it: it stays
/// mounted and keeps its state, but drives nothing shared, such as the size
/// of a terminal it shows.
@view
class Covered extends InheritedComponent {
  const Covered({required this.covered, required super.child, super.key});

  final bool covered;

  /// Uncovered where no scope is above.
  static bool of(BuildContext context) =>
      context.dependOnInheritedComponentOfExactType<Covered>()?.covered ??
      false;

  @override
  bool updateShouldNotify(Covered oldComponent) =>
      covered != oldComponent.covered;
}
