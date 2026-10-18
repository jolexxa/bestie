import 'package:bestie_chat_view/src/view/components/timeline_marker.dart';
import 'package:bestie_chat_view/src/view/components/tool_label.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

Component _themed(Component child) => AppTheme(
  data: appThemeDefault,
  child: TuiTheme(data: appThemeDefault.tui, child: child),
);

const _label = [
  LabelSpan('Compacted ', SpanRole.literal),
  LabelSpan('~48k', SpanRole.value),
  LabelSpan(' tokens', SpanRole.literal),
];

Component _marker({
  bool selected = false,
  bool spinning = false,
  double? progress,
  MarkerFact? fact = const MarkerFact('2:05 PM'),
}) => _themed(
  TimelineMarker(
    glyph: '⧉',
    glyphColor: appThemeDefault.accent.text,
    label: _label,
    selected: selected,
    spinning: spinning,
    progress: progress,
    fact: fact,
  ),
);

String _row(NoctermTester tester) =>
    tester.terminalState.getText().split('\n').first;

Cell? _cell(NoctermTester tester, int column) =>
    tester.terminalState.getCellAt(column, 0);

void main() {
  group('MarkerFit', () {
    const label = [
      LabelSpan('Qwen3 Coder', SpanRole.value),
      LabelSpan(' on ', SpanRole.literal),
      LabelSpan('OpenRouter', SpanRole.value),
    ];
    const fact = MarkerFact('262k context', short: '262k');

    MarkerFit at(int width, {MarkerFact? fact = fact}) =>
        MarkerFit.of(label: label, fact: fact, width: width);

    test('keeps the leader and the whole fact when there is room', () {
      expect(at(42).leader, isTrue);
      expect(at(42).fact, '262k context');
    });

    test('shortens the fact first', () {
      expect(at(41).leader, isTrue);
      expect(at(41).fact, '262k');
    });

    test('lets the leader go next, then wraps the label', () {
      for (final width in [33, 20]) {
        expect(at(width).leader, isFalse, reason: '$width');
        expect(at(width).fact, '262k', reason: '$width');
      }
    });

    test('drops the fact only once the widest word barely fits', () {
      expect(at(12).fact, isNull);
      expect(at(12).leader, isFalse);
    });

    test('a marker without a fact keeps its leader while the label fits', () {
      expect(at(29, fact: null).leader, isTrue);
      expect(at(28, fact: null).leader, isFalse);
      expect(at(28, fact: null).fact, isNull);
    });
  });

  group('TimelineMarker', () {
    for (final width in [80, 40]) {
      test('leads to the fact at the row end at $width columns', () async {
        await testNocterm('marker $width', size: Size(width.toDouble(), 1), (
          tester,
        ) async {
          await tester.pumpComponent(_marker());

          final row = _row(tester);
          expect(row, startsWith('⧉ Compacted ~48k tokens ╌'));
          expect(row, endsWith('╌ 2:05 PM'));
          expect(row.length, width);
          expect(_cell(tester, 0)?.style.color, appThemeDefault.accent.text);
          expect(_cell(tester, 0)?.style.fontWeight, FontWeight.bold);
          expect(_cell(tester, 2)?.style.color, appThemeDefault.textSecondary);
          expect(_cell(tester, 12)?.style.color, appThemeDefault.text);
          expect(
            _cell(tester, 25)?.style.color,
            appThemeDefault.textDisabled,
          );
          expect(
            _cell(tester, width - 1)?.style.color,
            appThemeDefault.textFaint,
          );
        });
      });
    }

    test('runs the leader to the edge without a fact', () async {
      await testNocterm('marker no fact', size: const Size(40, 1), (
        tester,
      ) async {
        await tester.pumpComponent(_marker(fact: null));

        expect(_row(tester), endsWith('╌╌╌'));
        expect(_row(tester).length, 40);
      });
    });

    test('spins in the glyph slot while it works', () async {
      await testNocterm('marker spinning', size: const Size(40, 1), (
        tester,
      ) async {
        await tester.pumpComponent(_marker(spinning: true));

        expect(_cell(tester, 0)?.char, isNot('⧉'));
        expect(_cell(tester, 0)?.style.color, appThemeDefault.info.text);
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('turns the leader into a meter with progress', () async {
      await testNocterm('marker progress', size: const Size(40, 1), (
        tester,
      ) async {
        await tester.pumpComponent(
          _marker(progress: 0.5, fact: const MarkerFact('50%')),
        );

        final row = _row(tester);
        expect(row, isNot(contains(TimelineMarker.leaderGlyph)));
        expect(row, contains('█'));
        expect(row, contains('░'));
        expect(row, endsWith(' 50%'));
      });
    });

    test('goes bold in text when selected', () async {
      await testNocterm('marker selected', size: const Size(40, 1), (
        tester,
      ) async {
        await tester.pumpComponent(_marker(selected: true));

        expect(_cell(tester, 2)?.style.color, appThemeDefault.text);
        expect(_cell(tester, 2)?.style.fontWeight, FontWeight.bold);
        expect(_cell(tester, 12)?.style.color, appThemeDefault.text);
        expect(_cell(tester, 12)?.style.fontWeight, FontWeight.bold);
      });
    });
  });
}
