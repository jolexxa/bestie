import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

import 'chrome_harness.dart';

const _reading = ContextReading(
  used: 48000,
  total: 262000,
  remainingPercent: 81,
);

const _model = ModelReading(model: 'qwen3-coder', effortLevel: 'medium');

Component _bar({
  int rows = 1,
  StatusLeading leading = _model,
  KeyHint? focusHint,
  double? remaining = 15.88,
  ContextReading? reading = _reading,
}) => chromed(
  StatusBar(
    rows: rows,
    leading: leading,
    focusHint: focusHint,
    remaining: remaining,
    reading: reading,
  ),
);

Future<void> _golden(
  String name,
  Size size,
  Component bar, {
  Map<String, String>? environment,
}) => testNocterm(name, size: size, (tester) async {
  await tester.pumpComponent(bar);
  await expectGolden(tester, name, environment: environment);
});

void main() {
  group('StatusLeading', () {
    test('a model reading compares by value', () {
      expect(
        _model,
        const ModelReading(model: 'qwen3-coder', effortLevel: 'medium'),
      );
      expect(
        _model.hashCode,
        const ModelReading(
          model: 'qwen3-coder',
          effortLevel: 'medium',
        ).hashCode,
      );
      expect(_model, isNot(const ModelReading(model: 'qwen3-coder')));
    });

    test('a hint reading compares by its hints in order', () {
      const close = KeyHint('Esc', 'Close');
      const pages = KeyHint('Tab', 'Pages');
      expect(
        const HintReading([close, pages]),
        const HintReading([close, pages]),
      );
      expect(
        const HintReading([close, pages]).hashCode,
        const HintReading([close, pages]).hashCode,
      );
      expect(
        const HintReading([close, pages]),
        isNot(const HintReading([pages, close])),
      );
      expect(const HintReading([close]), isNot(const HintReading([])));
    });
  });

  group('StatusBar', () {
    const tab = KeyHint('Tab', 'Inspector');
    const keyed = ModelReading(
      model: 'qwen3-coder',
      effortLevel: 'medium',
      effortKey: 'Ctrl+E',
    );

    test('leads with where Tab goes and names the effort key', () async {
      await testNocterm('focus and effort', size: referenceM, (tester) async {
        await tester.pumpComponent(_bar(leading: keyed, focusHint: tab));
        final text = screenText(tester);
        expect(
          text,
          startsWith('    Tab Inspector   qwen3-coder  Ctrl+E effort medium'),
        );
        final key = tester.terminalState
            .getCellAt(text.indexOf('Ctrl+E'), 0)!
            .style;
        expect(key.color, appThemeDefault.textFaint);
      });
    });

    test('gives up the effort key first, then the Tab hint', () async {
      final widths = {
        for (var width = 120; width > 40; width--) width: '',
      };
      for (final width in widths.keys) {
        await testNocterm('drop at $width', size: Size(width.toDouble(), 1), (
          tester,
        ) async {
          await tester.pumpComponent(
            _bar(leading: keyed, focusHint: tab, remaining: null),
          );
          widths[width] = screenText(tester);
        });
      }
      final rows = widths.values.toList();
      final lastKeyed = rows.lastIndexWhere((row) => row.contains('Ctrl+E'));
      final lastTab = rows.lastIndexWhere((row) => row.contains('Inspector'));
      final lastModel = rows.lastIndexWhere(
        (row) => row.contains('qwen3-coder'),
      );
      expect(lastKeyed, lessThan(lastTab));
      expect(lastTab, lessThan(lastModel));
      expect(rows[lastKeyed + 1], contains('Inspector'));
    });

    test(
      'at M reads the model, the palette key, the balance and the meter',
      () => _golden('status_bar_m', referenceM, _bar()),
    );

    test(
      'at S the gaps close first',
      () => _golden('status_bar_s', referenceS, _bar()),
    );

    test(
      'at XS it takes two rows',
      () => _golden('status_bar_xs', referenceXs, _bar(rows: 2)),
    );

    test(
      'at XS on one row the model and the balance go',
      () => _golden('status_bar_xs_one_row', referenceXs, _bar()),
    );

    test(
      'tiny keeps only the palette key and the numbers',
      () => _golden('status_bar_tiny', referenceTiny, _bar()),
    );

    test(
      "reads an overlay's keys in place of the model",
      () => _golden(
        'status_bar_hints',
        referenceM,
        _bar(
          leading: const HintReading([
            KeyHint('Esc', 'Close'),
            KeyHint('Tab', 'Pages'),
          ]),
        ),
      ),
    );

    test(
      'reads a model alone when it cannot think',
      () => _golden(
        'status_bar_no_think',
        referenceM,
        _bar(
          leading: const ModelReading(model: 'gpt-4o-mini'),
          remaining: null,
        ),
      ),
    );

    test(
      'has nothing on the right but the palette before a conversation',
      () => _golden(
        'status_bar_bare',
        referenceM,
        _bar(
          leading: const ModelReading(model: ''),
          remaining: null,
          reading: null,
        ),
      ),
    );

    test('warns when the balance runs low', () async {
      await testNocterm('low balance', size: referenceM, (tester) async {
        await tester.pumpComponent(_bar(remaining: 0.5));
        final text = screenText(tester);
        final column = text.indexOf(r'$0.50');
        expect(column, greaterThan(0));
        expect(
          tester.terminalState.getCellAt(column, 0)!.style.color,
          appThemeDefault.warning.text,
        );
      });
    });

    test('colors the model muted and the effort level as reasoning', () async {
      await testNocterm('model colors', size: referenceM, (tester) async {
        await tester.pumpComponent(_bar());
        final text = screenText(tester);
        expect(
          tester.terminalState.getCellAt(sidePaddingM, 0)!.style.color,
          appThemeDefault.textMuted,
        );
        expect(
          tester.terminalState
              .getCellAt(text.indexOf('medium'), 0)!
              .style
              .color,
          appThemeDefault.chatReasoning,
        );
        expect(
          tester.terminalState
              .getCellAt(text.indexOf('effort'), 0)!
              .style
              .color,
          appThemeDefault.textFaint,
        );
      });
    });
  });
}
