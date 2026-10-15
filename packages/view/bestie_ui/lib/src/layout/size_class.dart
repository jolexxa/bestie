import 'package:bestie_ui/src/layout/breakpoints.dart';
import 'package:intentions/intentions.dart';
import 'package:meta/meta.dart';
import 'package:nocterm/nocterm.dart';

/// The terminal's width class and height class. The terminal alone decides
/// it, so nothing shifts when a zone, queue or palette appears.
@model
@immutable
class SizeClass {
  const SizeClass({required this.width, required this.height});

  /// The class of a terminal of [size].
  SizeClass.at(Size size)
    : width = WidthClass.at(size.width.floor()),
      height = HeightClass.at(size.height.floor());

  /// The class provided by the nearest [SizeClassProvider].
  static SizeClass of(BuildContext context) {
    final scope = context.dependOnInheritedComponentOfExactType<_Scope>();
    return scope!.sizeClass;
  }

  final WidthClass width;
  final HeightClass height;

  @override
  bool operator ==(Object other) =>
      other is SizeClass && other.width == width && other.height == height;

  @override
  int get hashCode => Object.hash(width, height);

  @override
  String toString() => 'SizeClass(${width.name}, ${height.name})';
}

/// Classifies the room it is given and provides the result below. Placed at
/// the app root, where the room is the terminal.
@view
class SizeClassProvider extends StatelessComponent {
  const SizeClassProvider({required this.child, super.key});

  final Component child;

  @override
  Component build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => _Scope(
        sizeClass: SizeClass.at(
          Size(constraints.maxWidth, constraints.maxHeight),
        ),
        child: child,
      ),
    );
  }
}

class _Scope extends InheritedComponent {
  const _Scope({required this.sizeClass, required super.child});

  final SizeClass sizeClass;

  @override
  bool updateShouldNotify(_Scope oldComponent) =>
      sizeClass != oldComponent.sizeClass;
}
