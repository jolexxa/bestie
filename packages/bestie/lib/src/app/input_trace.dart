import 'dart:async';

import 'package:app_use_case/app_use_case.dart';
import 'package:diagnostics/diagnostics.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';
import 'package:rxdart/rxdart.dart';

/// Counts per sampling interval. Never retains the bytes or events.
@model
final class InputCounts {
  int reads = 0;
  int passedToParser = 0;
  int keys = 0;
  int mouse = 0;
  int unhandledKeys = 0;
  int unhandledPastes = 0;

  String sample() {
    final line =
        'reads=$reads parser=$passedToParser keys=$keys mouse=$mouse '
        'unhandledKeys=$unhandledKeys unhandledPastes=$unhandledPastes';
    reads = passedToParser = keys = mouse = unhandledKeys = unhandledPastes = 0;
    return line;
  }
}

/// An opt-in heartbeat with input routing totals. Raw terminal listeners
/// and focused controls get first refusal at each stage.
@view
class InputTrace extends StatefulComponent {
  const InputTrace({
    required this.counts,
    required this.overlay,
    required this.focus,
    required this.binding,
    required this.child,
    super.key,
  });

  final InputCounts counts;
  final ValueStream<AppOverlay> overlay;
  final ValueStream<KeyFocus> focus;
  final TerminalBinding binding;
  final Component child;

  @override
  State<InputTrace> createState() => _InputTraceState();
}

class _InputTraceState extends State<InputTrace> {
  late final Timer _heartbeat;
  late final StreamSubscription<KeyboardEvent> _keys;
  late final StreamSubscription<MouseEvent> _mouse;

  @override
  void initState() {
    super.initState();
    final binding = component.binding;
    _keys = binding.keyboardEvents.listen((_) => component.counts.keys++);
    _mouse = binding.mouseEvents.listen((_) => component.counts.mouse++);
    _heartbeat = Timer.periodic(const Duration(seconds: 1), (_) {
      Diagnostics.log(
        'input',
        'overlay=${component.overlay.value.name} '
            'focus=${component.focus.value.name} '
            'writing=${binding.terminal.backend.isWriteInFlight} '
            '${component.counts.sample()}',
      );
    });
  }

  @override
  void dispose() {
    _heartbeat.cancel();
    unawaited(_keys.cancel());
    unawaited(_mouse.cancel());
    super.dispose();
  }

  @override
  Component build(BuildContext context) => InputListener(
    onInput: (bytes) {
      if (bytes.isNotEmpty) component.counts.passedToParser++;
      return false;
    },
    child: Focusable(
      focused: true,
      onKeyEvent: (_) {
        component.counts.unhandledKeys++;
        return false;
      },
      onPaste: (_) {
        component.counts.unhandledPastes++;
        return false;
      },
      child: component.child,
    ),
  );
}
