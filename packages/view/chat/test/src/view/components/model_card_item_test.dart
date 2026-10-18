import 'package:bestie_chat_view/src/view/components/model_card_item.dart';
import 'package:bestie_chat_view/src/view/components/timeline_marker.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

Component _themed(Component child) => AppTheme(
  data: appThemeDefault,
  child: TuiTheme(data: appThemeDefault.tui, child: child),
);

const _ready = ModelSnapshot.remote(
  modelId: 'qwen/qwen3-coder',
  displayName: 'Qwen3 Coder',
  contextSize: 262144,
  provider: 'OpenRouter',
);

ModelSnapshot _loading({double? progress}) => ModelSnapshot(
  modelId: 'qwen3-8b',
  displayName: 'Qwen 3 8B',
  contextSize: 40960,
  provider: 'Local models',
  phase: ModelCardPhase.loading,
  progress: progress,
);

String _row(NoctermTester tester) =>
    tester.terminalState.getText().split('\n').first;

void main() {
  group('ModelCardItem', () {
    test('names the model, who serves it, and its context', () async {
      await testNocterm('model ready', size: const Size(60, 1), (
        tester,
      ) async {
        await tester.pumpComponent(
          _themed(const ModelCardItem(card: _ready, selected: false)),
        );

        expect(
          _row(tester),
          startsWith('${ModelCardItem.glyph} Qwen3 Coder on OpenRouter ╌'),
        );
        expect(_row(tester), endsWith('╌ 262k context'));
        expect(
          tester.terminalState.getCellAt(0, 0)?.style.color,
          appThemeDefault.info.text,
        );
      });
    });

    test('wraps the name and provider and keeps the short fact', () async {
      await testNocterm('model narrow', size: const Size(20, 3), (
        tester,
      ) async {
        await tester.pumpComponent(
          _themed(const ModelCardItem(card: _ready, selected: false)),
        );

        final rows = tester.terminalState.getText().split('\n');
        expect(rows[0], startsWith('${ModelCardItem.glyph} Qwen3 Coder'));
        expect(rows[0], endsWith(' 262k'));
        expect(rows[0], isNot(contains('context')));
        expect(rows[1].trimRight(), '  on OpenRouter');
      });
    });

    test('meters a loading model that reports how far it has come', () async {
      await testNocterm('model loading progress', size: const Size(60, 1), (
        tester,
      ) async {
        await tester.pumpComponent(
          _themed(
            ModelCardItem(card: _loading(progress: 0.45), selected: false),
          ),
        );

        final row = _row(tester);
        expect(row, contains('Loading Qwen 3 8B █'));
        expect(row, endsWith('░ 45%'));
        expect(row, isNot(contains(ModelCardItem.glyph)));
        await tester.pumpComponent(const SizedBox());
      });
    });

    test('spins on a plain leader while the load is unmeasured', () async {
      await testNocterm('model loading', size: const Size(60, 1), (
        tester,
      ) async {
        await tester.pumpComponent(
          _themed(ModelCardItem(card: _loading(), selected: false)),
        );

        final row = _row(tester);
        expect(row, contains('Loading Qwen 3 8B ╌'));
        expect(row, endsWith(TimelineMarker.leaderGlyph));
        expect(
          tester.terminalState.getCellAt(0, 0)?.style.color,
          appThemeDefault.info.text,
        );
        await tester.pumpComponent(const SizedBox());
      });
    });
  });
}
