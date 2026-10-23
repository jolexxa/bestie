import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// Adds mouse affordances to a list item without imposing any visuals of its
/// own.
@view
class Hoverable extends StatefulComponent {
  const Hoverable({
    required this.builder,
    this.onTap,
    this.onActivate,
    super.key,
  });

  /// Builds the wrapped content for the current hover state.
  final Component Function(BuildContext context, {required bool hovered})
  builder;

  /// Called on a single click — the equivalent of moving selection here.
  /// The innermost Hoverable under the pointer takes the click; the ones
  /// around it let it go.
  final VoidCallback? onTap;

  /// Called on a double click — the equivalent of pressing Enter.
  final VoidCallback? onActivate;

  @override
  State<Hoverable> createState() => _HoverableState();
}

class _HoverableState extends State<Hoverable> {
  bool _hovered = false;

  /// Whether a Hoverable inside this one took the click in flight.
  bool _claimed = false;

  void _setHovered({required bool value}) {
    if (!mounted || _hovered == value) return;
    setState(() => _hovered = value);
  }

  void _enter(MouseEvent _) => _setHovered(value: true);

  void _exit(MouseEvent _) => _setHovered(value: false);

  void _pressed(TapDownDetails _) => _claimed = false;

  void _tapped() {
    if (_claimed) {
      _claimed = false;
      return;
    }
    for (
      var outer = context.findAncestorStateOfType<_HoverableState>();
      outer != null;
      outer = outer.context.findAncestorStateOfType<_HoverableState>()
    ) {
      outer._claimed = true;
    }
    component.onTap?.call();
  }

  @override
  Component build(BuildContext context) {
    return MouseRegion(
      onEnter: _enter,
      onExit: _exit,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: component.onTap == null ? null : _pressed,
        onTap: component.onTap == null ? null : _tapped,
        onDoubleTap: component.onActivate,
        child: component.builder(context, hovered: _hovered),
      ),
    );
  }
}
