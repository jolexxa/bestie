import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:nocterm/nocterm.dart' hide isEmpty;
import 'package:test/test.dart';

KeyboardEvent _press(LogicalKey key) => KeyboardEvent(logicalKey: key);

/// A host over one [SelectableHandler] whose settings change in place.
class _Harness extends StatefulComponent {
  const _Harness({super.key, this.selected = false});

  final bool selected;

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  late bool _selected = component.selected;
  bool _claims = true;
  bool _showsHandler = true;
  String _label = 'row';
  late SelectionInputController controller;

  void update({
    bool? selected,
    bool? claims,
    bool? showsHandler,
    String? label,
  }) => setState(() {
    _selected = selected ?? _selected;
    _claims = claims ?? _claims;
    _showsHandler = showsHandler ?? _showsHandler;
    _label = label ?? _label;
  });

  @override
  Component build(BuildContext context) => SelectionInputHost(
    child: Builder(
      builder: (context) {
        controller = SelectionInputHost.of(context);
        return _showsHandler
            ? SelectableHandler(
                selected: _selected,
                onKey: (_) => _claims,
                child: Text(_label),
              )
            : Text(_label);
      },
    ),
  );
}

void main() {
  group('SelectionInputController', () {
    test('tryHandle returns false when no handler is bound', () {
      final controller = SelectionInputController();
      expect(controller.hasHandler, isFalse);
      expect(controller.tryHandle(_press(LogicalKey.arrowUp)), isFalse);
    });

    test('bind installs a handler; tryHandle routes through it', () {
      final controller = SelectionInputController();
      final owner = Object();
      KeyboardEvent? seen;
      controller.bind(owner, (event) {
        seen = event;
        return true;
      });
      expect(controller.hasHandler, isTrue);
      final event = _press(LogicalKey.enter);
      expect(controller.tryHandle(event), isTrue);
      expect(seen, same(event));
    });

    test('unbind by the current owner releases the handler', () {
      final controller = SelectionInputController();
      final owner = Object();
      controller
        ..bind(owner, (_) => true)
        ..unbind(owner);
      expect(controller.hasHandler, isFalse);
      expect(controller.tryHandle(_press(LogicalKey.enter)), isFalse);
    });

    test(
      'unbind by a stale owner is a no-op when a new owner has bound',
      () {
        // Simulates a rebuild race where a new item binds before the old
        // item's dispose runs. The stale unbind must NOT clobber the
        // newer binding.
        final controller = SelectionInputController();
        final oldOwner = Object();
        final newOwner = Object();
        controller
          ..bind(oldOwner, (_) => false)
          ..bind(newOwner, (_) => true)
          // Old owner's dispose fires LAST — must not unbind the new one.
          ..unbind(oldOwner);

        expect(controller.hasHandler, isTrue);
        expect(controller.tryHandle(_press(LogicalKey.arrowDown)), isTrue);
      },
    );

    test('handler can choose not to consume the event', () {
      final controller = SelectionInputController()
        ..bind(Object(), (_) => false);
      expect(controller.tryHandle(_press(LogicalKey.escape)), isFalse);
    });
  });

  group('SelectionInputHost', () {
    test('hands out a detached controller with no host above', () async {
      await testNocterm('detached', (tester) async {
        late SelectionInputController found;
        await tester.pumpComponent(
          Builder(
            builder: (context) {
              found = SelectionInputHost.of(context);
              return const SizedBox();
            },
          ),
        );
        expect(found.tryHandle(_press(LogicalKey.enter)), isFalse);
      });
    });

    test('shares one controller with its subtree across rebuilds', () async {
      await testNocterm('shared', (tester) async {
        final harness = GlobalKey<_HarnessState>();
        await tester.pumpComponent(_Harness(key: harness));
        final first = harness.currentState!.controller;

        harness.currentState!.update(label: 'again');
        await tester.pump();
        expect(screenText(tester), startsWith('again'));
        expect(harness.currentState!.controller, same(first));
      });
    });
  });

  group('SelectableHandler', () {
    test('claims keys while selected, takes its new handler, and lets go '
        'when deselected or removed', () async {
      await testNocterm('handler', (tester) async {
        final harness = GlobalKey<_HarnessState>();
        await tester.pumpComponent(_Harness(key: harness, selected: true));
        final state = harness.currentState!;
        final controller = state.controller;
        expect(screenText(tester), startsWith('row'));
        expect(controller.tryHandle(_press(LogicalKey.enter)), isTrue);

        state.update(claims: false);
        await tester.pump();
        expect(controller.hasHandler, isTrue);
        expect(controller.tryHandle(_press(LogicalKey.enter)), isFalse);

        state.update(selected: false);
        await tester.pump();
        expect(controller.hasHandler, isFalse);

        state.update(label: 'still row');
        await tester.pump();
        expect(controller.hasHandler, isFalse);

        state.update(selected: true);
        await tester.pump();
        expect(controller.hasHandler, isTrue);

        state.update(showsHandler: false);
        await tester.pump();
        expect(controller.hasHandler, isFalse);
      });
    });

    test('claims nothing while never selected', () async {
      await testNocterm('unselected', (tester) async {
        late SelectionInputController controller;
        await tester.pumpComponent(
          SelectionInputHost(
            child: Builder(
              builder: (context) {
                controller = SelectionInputHost.of(context);
                return SelectableHandler(
                  selected: false,
                  onKey: (_) => true,
                  child: const SizedBox(),
                );
              },
            ),
          ),
        );
        expect(controller.hasHandler, isFalse);
      });
    });
  });
}
