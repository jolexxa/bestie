import 'package:markdown_highlighted/markdown_highlighted.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

const Color _backdrop = Color(0xFF282A36);
const Color _otherBackdrop = Color(0xFF362A28);

const HighlightTheme _scoped = HighlightTheme(
  styles: {},
  background: _backdrop,
);

const HighlightTheme _other = HighlightTheme(
  styles: {},
  background: _otherBackdrop,
);

/// Reports the highlight theme its context resolves to.
class _Capture extends StatelessComponent {
  const _Capture({required this.onBuild});

  final void Function(HighlightTheme theme) onBuild;

  @override
  Component build(BuildContext context) {
    onBuild(HighlightThemeScope.of(context));
    return const SizedBox();
  }
}

/// Holds a [HighlightThemeScope] whose data can be swapped without rebuilding
/// the tree around it, the shape a live theme change takes.
class _Swapper extends StatefulComponent {
  const _Swapper({required this.initial, required this.onReady});

  final HighlightTheme initial;
  final void Function(void Function(HighlightTheme)) onReady;

  @override
  State<_Swapper> createState() => _SwapperState();
}

class _SwapperState extends State<_Swapper> {
  late HighlightTheme _data = component.initial;

  @override
  void initState() {
    super.initState();
    component.onReady((next) => setState(() => _data = next));
  }

  @override
  Component build(BuildContext context) => Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 20,
      height: 3,
      child: HighlightThemeScope(
        data: _data,
        child: const MarkdownView('```\nx\n```'),
      ),
    ),
  );
}

Color? _backgroundOfX(NoctermTester tester) =>
    tester.terminalState.getCellAt(0, 0)?.style.backgroundColor;

void main() {
  group('HighlightThemeScope', () {
    test('falls back to dracula with no scope installed', () async {
      HighlightTheme? captured;
      await testNocterm('unscoped', (tester) async {
        await tester.pumpComponent(
          _Capture(onBuild: (theme) => captured = theme),
        );
      });
      expect(captured, same(HighlightTheme.dracula));
    });

    test('provides its data', () async {
      HighlightTheme? captured;
      await testNocterm('scoped', (tester) async {
        await tester.pumpComponent(
          HighlightThemeScope(
            data: _scoped,
            child: _Capture(onBuild: (theme) => captured = theme),
          ),
        );
      });
      expect(captured, same(_scoped));
    });

    test('notifies only when its theme is a different instance', () {
      const child = SizedBox();
      const scope = HighlightThemeScope(data: _scoped, child: child);
      expect(
        scope.updateShouldNotify(
          const HighlightThemeScope(data: _scoped, child: child),
        ),
        isFalse,
      );
      expect(
        scope.updateShouldNotify(
          const HighlightThemeScope(data: _other, child: child),
        ),
        isTrue,
      );
    });
  });

  group('MarkdownView under a scope', () {
    test('backs code blocks with the scope theme', () async {
      await testNocterm('scoped code', (tester) async {
        await tester.pumpComponent(
          const Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 20,
              height: 3,
              child: HighlightThemeScope(
                data: _scoped,
                child: MarkdownView('```\nx\n```'),
              ),
            ),
          ),
        );
        expect(_backgroundOfX(tester), _backdrop);
      });
    });

    test('lets a view override the scope', () async {
      await testNocterm('view override', (tester) async {
        await tester.pumpComponent(
          const Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 20,
              height: 3,
              child: HighlightThemeScope(
                data: _scoped,
                child: MarkdownView('```\nx\n```', highlightTheme: _other),
              ),
            ),
          ),
        );
        expect(_backgroundOfX(tester), _otherBackdrop);
      });
    });

    test('repaints when the scope swaps its theme in place', () async {
      await testNocterm('scope swap', (tester) async {
        late void Function(HighlightTheme) swap;
        await tester.pumpComponent(
          _Swapper(initial: _scoped, onReady: (fn) => swap = fn),
        );
        expect(_backgroundOfX(tester), _backdrop);

        swap(_other);
        await tester.pump();

        expect(_backgroundOfX(tester), _otherBackdrop);
      });
    });
  });
}
