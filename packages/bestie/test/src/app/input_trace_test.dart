import 'dart:async';

import 'package:app_use_case/app_use_case.dart';
import 'package:bestie/src/app/input_trace.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocterm/nocterm.dart';
import 'package:rxdart/rxdart.dart';
import 'package:test/test.dart';

class _Binding extends Mock implements TerminalBinding {}

void main() {
  test('counts only unclaimed input and never includes its contents', () async {
    final binding = _Binding();
    final keys = StreamController<KeyboardEvent>.broadcast(sync: true);
    final mouse = StreamController<MouseEvent>.broadcast(sync: true);
    final focus = BehaviorSubject.seeded(KeyFocus.chat);
    final overlay = BehaviorSubject.seeded(AppOverlay.none);
    addTearDown(keys.close);
    addTearDown(mouse.close);
    addTearDown(overlay.close);
    addTearDown(focus.close);
    when(() => binding.keyboardEvents).thenAnswer((_) => keys.stream);
    when(() => binding.mouseEvents).thenAnswer((_) => mouse.stream);
    final counts = InputCounts();
    await testNocterm('input trace', (tester) async {
      await tester.pumpComponent(
        InputTrace(
          counts: counts,
          binding: binding,
          focus: focus.stream,
          overlay: overlay.stream,
          child: Focusable(
            focused: true,
            onKeyEvent: (event) => event.logicalKey == LogicalKey.keyO,
            child: const SizedBox(),
          ),
        ),
      );
      await tester.sendRawBytes([15]);
      for (final key in [LogicalKey.keyO, LogicalKey.keyP]) {
        final event = KeyboardEvent(
          logicalKey: key,
          modifiers: const ModifierKeys(ctrl: true),
        );
        keys.add(event);
        await tester.sendKeyEvent(event);
      }
      mouse.add(
        const MouseEvent(button: MouseButton.left, x: 0, y: 0, pressed: true),
      );
      await tester.paste('private clipboard data');
      expect(
        counts.sample(),
        'reads=0 parser=1 keys=2 mouse=1 unhandledKeys=1 unhandledPastes=1',
      );
      expect(
        counts.sample(),
        'reads=0 parser=0 keys=0 mouse=0 unhandledKeys=0 unhandledPastes=0',
      );
      await tester.pumpComponent(const SizedBox());
      expect(keys.hasListener, isFalse);
      expect(mouse.hasListener, isFalse);
    });
  });
}
