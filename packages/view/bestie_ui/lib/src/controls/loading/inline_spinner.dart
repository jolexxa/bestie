import 'dart:async';

import 'package:bestie_ui/src/effects/motion.dart';
import 'package:bestie_ui/src/theme/app_theme.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

@view
class InlineSpinner extends StatefulComponent {
  const InlineSpinner({super.key, this.color, this.backgroundColor});

  /// Override for the spinner glyph color. Defaults to the live role.
  final Color? color;

  /// Fill behind the glyph, for a spinner set on a colored band.
  final Color? backgroundColor;

  @override
  State<InlineSpinner> createState() => _InlineSpinnerState();
}

class _InlineSpinnerState extends State<InlineSpinner> {
  static const List<String> _frames = <String>[
    ' ',
    '·',
    '∶',
    '∷',
    '░',
    '▒',
    '▓',
    '█',
    '█',
    '▓',
    '▒',
    '░',
    '∷',
    '∶',
    '.',
  ];

  static const Duration _interval = Duration(milliseconds: 120);

  Timer? _timer;
  var _index = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTimer(moving: !Motion.isStill(context));
  }

  void _syncTimer({required bool moving}) {
    if (moving == (_timer != null)) return;
    _timer?.cancel();
    _timer = null;
    if (!moving) return;
    _timer = Timer.periodic(_interval, (_) {
      if (!mounted) return;
      setState(() {
        _index = (_index + 1) % _frames.length;
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    return Text(
      _frames[_index],
      style: TextStyle(
        color: component.color ?? theme.info.text,
        backgroundColor: component.backgroundColor,
      ),
    );
  }
}
