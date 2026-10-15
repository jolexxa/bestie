import 'package:markdown_highlighted/markdown_highlighted.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

const Color _scopeInk = Color(0xFF112233);
const Color _overrideInk = Color(0xFF445566);
const Color _backdrop = Color(0xFF282A36);
const Color _otherBackdrop = Color(0xFF362A28);

const MarkdownTheme _prose = MarkdownTheme(
  h4Style: TextStyle(color: _scopeInk),
);

const HighlightTheme _code = HighlightTheme(styles: {}, background: _backdrop);

const HighlightTheme _otherCode = HighlightTheme(
  styles: {},
  background: _otherBackdrop,
);

const MathTheme _math = MathTheme(
  tagger: tagSymbols,
  slotStyles: [TextStyle(color: _scopeInk)],
);

const MarkdownStyles _scoped = MarkdownStyles(
  markdown: _prose,
  highlight: _code,
  math: _math,
);

/// Reports the styles its context resolves to.
class _Capture extends StatelessComponent {
  const _Capture({required this.onBuild});

  final void Function(MarkdownStyles styles) onBuild;

  @override
  Component build(BuildContext context) {
    onBuild(MarkdownScope.of(context));
    return const SizedBox();
  }
}

/// Holds a [MarkdownScope] whose data can be swapped without rebuilding the
/// tree around it, the shape a live theme change takes.
class _Swapper extends StatefulComponent {
  const _Swapper({
    required this.initial,
    required this.onReady,
    required this.child,
  });

  final MarkdownStyles initial;
  final void Function(void Function(MarkdownStyles)) onReady;
  final Component child;

  @override
  State<_Swapper> createState() => _SwapperState();
}

class _SwapperState extends State<_Swapper> {
  late MarkdownStyles _data = component.initial;

  @override
  void initState() {
    super.initState();
    component.onReady((next) => setState(() => _data = next));
  }

  @override
  Component build(BuildContext context) =>
      MarkdownScope(data: _data, child: component.child);
}

/// A small pane in the top-left corner, so cell (0, 0) is the view's first
/// character.
Component _paned(Component child) => Align(
  alignment: Alignment.topLeft,
  child: SizedBox(width: 20, height: 3, child: child),
);

Color? _colorAt(NoctermTester tester, int x) =>
    tester.terminalState.getCellAt(x, 0)?.style.color;

Color? _backgroundAt(NoctermTester tester, int x) =>
    tester.terminalState.getCellAt(x, 0)?.style.backgroundColor;

void main() {
  group('MarkdownStyles', () {
    test('compares prose and math by value and code by identity', () {
      expect(
        _scoped,
        const MarkdownStyles(
          markdown: MarkdownTheme(h4Style: TextStyle(color: _scopeInk)),
          highlight: _code,
          math: MathTheme(
            tagger: tagSymbols,
            slotStyles: [TextStyle(color: _scopeInk)],
          ),
        ),
      );
      expect(_scoped.hashCode, _scoped.copyWith().hashCode);
      // A code theme equal in every field is still another instance.
      // ignore: prefer_const_constructors
      final twin = HighlightTheme(styles: const {}, background: _backdrop);
      expect(_scoped, isNot(_scoped.copyWith(highlight: twin)));
      expect(_scoped, isNot(_scoped.copyWith(markdown: const MarkdownTheme())));
      expect(_scoped, isNot(_scoped.copyWith(math: MathTheme.none)));
    });

    test('replaces only what copyWith is given', () {
      final copy = _scoped.copyWith(highlight: _otherCode);
      expect(copy.markdown, _prose);
      expect(copy.highlight, same(_otherCode));
      expect(copy.math, _math);
    });

    test(
      'the terminal styles are attribute-only prose, dracula and no math',
      () {
        expect(MarkdownStyles.terminal.markdown, MarkdownTheme.terminal());
        expect(MarkdownStyles.terminal.highlight, same(HighlightTheme.dracula));
        expect(MarkdownStyles.terminal.math, same(MathTheme.none));
      },
    );
  });

  group('MarkdownScope', () {
    test('falls back to the terminal styles with no scope installed', () async {
      MarkdownStyles? captured;
      await testNocterm('unscoped', (tester) async {
        await tester.pumpComponent(
          _Capture(onBuild: (styles) => captured = styles),
        );
      });
      expect(captured, same(MarkdownStyles.terminal));
    });

    test('provides its data', () async {
      MarkdownStyles? captured;
      await testNocterm('scoped', (tester) async {
        await tester.pumpComponent(
          MarkdownScope(
            data: _scoped,
            child: _Capture(onBuild: (styles) => captured = styles),
          ),
        );
      });
      expect(captured, same(_scoped));
    });

    test('notifies only when its styles change', () {
      const child = SizedBox();
      const scope = MarkdownScope(data: _scoped, child: child);
      expect(
        scope.updateShouldNotify(
          MarkdownScope(data: _scoped.copyWith(), child: child),
        ),
        isFalse,
      );
      expect(
        scope.updateShouldNotify(
          MarkdownScope(
            data: _scoped.copyWith(highlight: _otherCode),
            child: child,
          ),
        ),
        isTrue,
      );
    });
  });

  group('MarkdownView under a scope', () {
    test('paints headings with the scope prose theme', () async {
      await testNocterm('scoped heading', (tester) async {
        await tester.pumpComponent(
          _paned(
            const MarkdownScope(data: _scoped, child: MarkdownView('#### x')),
          ),
        );
        expect(_colorAt(tester, 0), _scopeInk);
      });
    });

    test('backs code blocks with the scope highlight theme', () async {
      await testNocterm('scoped code', (tester) async {
        await tester.pumpComponent(
          _paned(
            const MarkdownScope(
              data: _scoped,
              child: MarkdownView('```\nx\n```'),
            ),
          ),
        );
        expect(_backgroundAt(tester, 0), _backdrop);
      });
    });

    test('paints display math with the scope math theme', () async {
      await testNocterm('scoped math', (tester) async {
        await tester.pumpComponent(
          _paned(
            const MarkdownScope(data: _scoped, child: MarkdownView(r'$$a$$')),
          ),
        );
        final row = tester.terminalState.getTextAt(0, 0, length: 20) ?? '';
        expect(_colorAt(tester, row.indexOf('a')), _scopeInk);
      });
    });

    test('lets a view override each theme', () async {
      await testNocterm('view override', (tester) async {
        await tester.pumpComponent(
          _paned(
            const MarkdownScope(
              data: _scoped,
              child: MarkdownView(
                '#### x\n\n```\ny\n```',
                theme: MarkdownTheme(h4Style: TextStyle(color: _overrideInk)),
                highlightTheme: _otherCode,
              ),
            ),
          ),
        );
        expect(_colorAt(tester, 0), _overrideInk);
        expect(
          tester.terminalState.getCellAt(0, 1)?.style.backgroundColor,
          _otherBackdrop,
        );
      });
    });

    test('repaints when the scope swaps its styles in place', () async {
      await testNocterm('scope swap', (tester) async {
        late void Function(MarkdownStyles) swap;
        await tester.pumpComponent(
          _paned(
            _Swapper(
              initial: _scoped,
              onReady: (fn) => swap = fn,
              child: const MarkdownView('#### x\n\n```\ny\n```'),
            ),
          ),
        );
        expect(_colorAt(tester, 0), _scopeInk);
        expect(
          tester.terminalState.getCellAt(0, 1)?.style.backgroundColor,
          _backdrop,
        );

        swap(
          _scoped.copyWith(
            markdown: const MarkdownTheme(
              h4Style: TextStyle(color: _overrideInk),
            ),
            highlight: _otherCode,
          ),
        );
        await tester.pump();

        expect(_colorAt(tester, 0), _overrideInk);
        expect(
          tester.terminalState.getCellAt(0, 1)?.style.backgroundColor,
          _otherBackdrop,
        );
      });
    });
  });
}
