import 'package:markdown_highlighted/markdown_highlighted.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

const Color _scopeInk = Color(0xFF112233);
const Color _overrideInk = Color(0xFF445566);

const MarkdownTheme _scoped = MarkdownTheme(
  h4Style: TextStyle(color: _scopeInk),
);

/// Reports the markdown theme its context resolves to.
class _Capture extends StatelessComponent {
  const _Capture({required this.onBuild});

  final void Function(MarkdownTheme theme) onBuild;

  @override
  Component build(BuildContext context) {
    onBuild(MarkdownThemeScope.of(context));
    return const SizedBox();
  }
}

/// Holds a [MarkdownThemeScope] whose data can be swapped without rebuilding
/// the tree around it, the shape a live theme change takes.
class _Swapper extends StatefulComponent {
  const _Swapper({required this.initial, required this.onReady});

  final MarkdownTheme initial;
  final void Function(void Function(MarkdownTheme)) onReady;

  @override
  State<_Swapper> createState() => _SwapperState();
}

class _SwapperState extends State<_Swapper> {
  late MarkdownTheme _data = component.initial;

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
      child: MarkdownThemeScope(
        data: _data,
        child: const MarkdownView('#### x'),
      ),
    ),
  );
}

Color? _colorOfX(NoctermTester tester) =>
    tester.terminalState.getCellAt(0, 0)?.style.color;

void main() {
  group('MarkdownThemeScope', () {
    test('falls back to the terminal theme with no scope installed', () async {
      MarkdownTheme? captured;
      await testNocterm('unscoped', (tester) async {
        await tester.pumpComponent(
          _Capture(onBuild: (theme) => captured = theme),
        );
      });
      expect(captured, MarkdownTheme.terminal());
    });

    test('provides its data', () async {
      MarkdownTheme? captured;
      await testNocterm('scoped', (tester) async {
        await tester.pumpComponent(
          MarkdownThemeScope(
            data: _scoped,
            child: _Capture(onBuild: (theme) => captured = theme),
          ),
        );
      });
      expect(captured, _scoped);
    });

    test('notifies only when its theme changes by value', () {
      const child = SizedBox();
      const scope = MarkdownThemeScope(data: _scoped, child: child);
      expect(
        scope.updateShouldNotify(
          const MarkdownThemeScope(
            data: MarkdownTheme(h4Style: TextStyle(color: _scopeInk)),
            child: child,
          ),
        ),
        isFalse,
      );
      expect(
        scope.updateShouldNotify(
          const MarkdownThemeScope(data: MarkdownTheme(), child: child),
        ),
        isTrue,
      );
    });
  });

  group('MarkdownView under a scope', () {
    test('paints headings with the scope theme', () async {
      await testNocterm('scoped heading', (tester) async {
        await tester.pumpComponent(
          const Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 20,
              height: 3,
              child: MarkdownThemeScope(
                data: _scoped,
                child: MarkdownView('#### x'),
              ),
            ),
          ),
        );
        expect(_colorOfX(tester), _scopeInk);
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
              child: MarkdownThemeScope(
                data: _scoped,
                child: MarkdownView(
                  '#### x',
                  theme: MarkdownTheme(h4Style: TextStyle(color: _overrideInk)),
                ),
              ),
            ),
          ),
        );
        expect(_colorOfX(tester), _overrideInk);
      });
    });

    test('repaints when the scope swaps its theme in place', () async {
      await testNocterm('scope swap', (tester) async {
        late void Function(MarkdownTheme) swap;
        await tester.pumpComponent(
          _Swapper(initial: _scoped, onReady: (fn) => swap = fn),
        );
        expect(_colorOfX(tester), _scopeInk);

        swap(const MarkdownTheme(h4Style: TextStyle(color: _overrideInk)));
        await tester.pump();

        expect(_colorOfX(tester), _overrideInk);
      });
    });
  });
}
