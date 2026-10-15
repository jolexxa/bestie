import 'package:intentions/intentions.dart';
import 'package:meta/meta.dart';
import 'package:nocterm/nocterm.dart';

/// The reading direction below it.
@view
class Directionality extends InheritedComponent {
  const Directionality({
    required this.direction,
    required super.child,
    super.key,
  });

  final TextDirection direction;

  /// Defaults to left-to-right where no scope is above.
  static TextDirection of(BuildContext context) =>
      context
          .dependOnInheritedComponentOfExactType<Directionality>()
          ?.direction ??
      TextDirection.ltr;

  @override
  bool updateShouldNotify(Directionality oldComponent) =>
      direction != oldComponent.direction;
}

/// Insets named by reading direction.
@model
@immutable
class DirectionalInsets {
  const DirectionalInsets({
    this.start = 0,
    this.top = 0,
    this.end = 0,
    this.bottom = 0,
  });

  const DirectionalInsets.symmetric({
    double horizontal = 0,
    double vertical = 0,
  }) : start = horizontal,
       end = horizontal,
       top = vertical,
       bottom = vertical;

  final double start;
  final double top;
  final double end;
  final double bottom;

  EdgeInsets resolve(TextDirection direction) => switch (direction) {
    TextDirection.ltr => EdgeInsets.only(
      left: start,
      top: top,
      right: end,
      bottom: bottom,
    ),
    TextDirection.rtl => EdgeInsets.only(
      left: end,
      top: top,
      right: start,
      bottom: bottom,
    ),
  };

  @override
  bool operator ==(Object other) =>
      other is DirectionalInsets &&
      other.start == start &&
      other.top == top &&
      other.end == end &&
      other.bottom == bottom;

  @override
  int get hashCode => Object.hash(start, top, end, bottom);
}

/// [Padding] whose insets are resolved against the [Directionality] above.
@view
class DirectionalPadding extends StatelessComponent {
  const DirectionalPadding({
    required this.padding,
    required this.child,
    super.key,
  });

  final DirectionalInsets padding;
  final Component child;

  @override
  Component build(BuildContext context) => Padding(
    padding: padding.resolve(Directionality.of(context)),
    child: child,
  );
}

/// [Positioned] by start and end, resolved against the [Directionality]
/// above.
@view
class DirectionalPositioned extends StatelessComponent {
  const DirectionalPositioned({
    required this.child,
    this.start,
    this.top,
    this.end,
    this.bottom,
    this.width,
    this.height,
    super.key,
  });

  final double? start;
  final double? top;
  final double? end;
  final double? bottom;
  final double? width;
  final double? height;
  final Component child;

  @override
  Component build(BuildContext context) => Positioned.directional(
    textDirection: Directionality.of(context),
    start: start,
    top: top,
    end: end,
    bottom: bottom,
    width: width,
    height: height,
    child: child,
  );
}
