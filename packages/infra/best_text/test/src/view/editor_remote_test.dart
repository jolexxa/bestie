import 'package:best_text/best_text.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

const ai = Actor('ai');
const theme = EditorTheme(
  remote: {'ai': TextStyle(backgroundColor: Colors.green)},
  remoteFallback: TextStyle(backgroundColor: Colors.red),
);

Color? _backgroundAt(NoctermTester tester, int column, [int row = 0]) =>
    tester.terminalState.getCellAt(column, row)?.style.backgroundColor;

/// The registry a hosted editor shows, swappable while it is mounted.
final class _Props extends ChangeNotifier {
  _Props(this.controller, this.cursors);

  final EditorController controller;
  RemoteCursors? cursors;

  void show(RemoteCursors? value) {
    cursors = value;
    notifyListeners();
  }
}

class _Host extends StatefulComponent {
  const _Host(this.props);

  final _Props props;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  @override
  void initState() {
    super.initState();
    component.props.addListener(_changed);
  }

  @override
  void dispose() {
    component.props.removeListener(_changed);
    super.dispose();
  }

  void _changed() => setState(() {});

  @override
  Component build(BuildContext context) => Editor(
    controller: component.props.controller,
    width: 30,
    maxLines: 2,
    theme: theme,
    remoteCursors: component.props.cursors,
  );
}

void main() {
  group('Editor remote cursors', () {
    test('paints each actor at its head and its selection in its style', () {
      return testNocterm('remote', (tester) async {
        final controller = EditorController(text: 'hello world');
        final authority = Authority(controller);
        addTearDown(authority.dispose);
        await tester.pumpComponent(
          Editor(
            controller: controller,
            width: 30,
            theme: theme,
            remoteCursors: authority.cursors,
          ),
        );
        AiPeer(authority).insert(5, ',', readAt: 0);
        await tester.pump();
        expect(
          tester.terminalState.getTextAt(0, 0, length: 12),
          'hello, world',
        );
        expect(_backgroundAt(tester, 6), Colors.green);
        expect(_backgroundAt(tester, 5), isNull);
        authority.cursors.place(
          const Actor('other'),
          const AnchoredRange(anchor: Anchor(0), head: Anchor(3)),
        );
        await tester.pump();
        expect(_backgroundAt(tester, 0), Colors.red);
        expect(_backgroundAt(tester, 2), Colors.red);
        expect(_backgroundAt(tester, 3), Colors.red);
        expect(_backgroundAt(tester, 4), isNull);
        authority.cursors.remove(ai);
        await tester.pump();
        expect(_backgroundAt(tester, 6), isNull);
      });
    });

    test('a cursor past the end of a row paints as a space', () {
      return testNocterm('row end', (tester) async {
        final controller = EditorController(text: 'ab');
        final cursors = RemoteCursors()..place(ai, AnchoredRange.cursor(2));
        await tester.pumpComponent(
          Editor(
            controller: controller,
            width: 30,
            theme: theme,
            remoteCursors: cursors,
          ),
        );
        expect(_backgroundAt(tester, 2), Colors.green);
        expect(tester.terminalState.getTextAt(2, 0, length: 1), ' ');
      });
    });

    test('cursors off screen are skipped and new registries are followed', () {
      return testNocterm('off screen', (tester) async {
        final controller = EditorController(text: 'one\ntwo\nthree')
          ..selection = Selection.cursor(0);
        final first = RemoteCursors()..place(ai, AnchoredRange.cursor(12));
        final props = _Props(controller, first);
        await tester.pumpComponent(_Host(props));
        expect(_backgroundAt(tester, 1), isNull);
        expect(_backgroundAt(tester, 1, 1), isNull);
        final second = RemoteCursors()..place(ai, AnchoredRange.cursor(1));
        props.show(second);
        await tester.pump();
        expect(_backgroundAt(tester, 1), Colors.green);
        second.place(ai, AnchoredRange.cursor(0));
        await tester.pump();
        expect(_backgroundAt(tester, 0), Colors.green);
        first.place(ai, AnchoredRange.cursor(2));
        await tester.pump();
        expect(_backgroundAt(tester, 2), isNull);
        props.show(null);
        await tester.pump();
        expect(_backgroundAt(tester, 0), isNull);
      });
    });
  });
}
