import 'package:bestie_chat_view/src/view/components/agents_zone/zone_fit.dart';
import 'package:bestie_chat_view/src/view/components/chat_pane.dart';
import 'package:bestie_chat_view/src/view/components/mascot_status_indicator.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

/// A regular M screen.
const _screen = Size(120, 30);

/// Its chat pane: the chat's share of the width, everything under the top
/// bar.
const _pane = Size(64, 29);

DropLayout<ScreenPart> _rows({
  bool zone = false,
  int queueRows = 0,
  Size screen = _screen,
}) => screenRowsOrder(
  SizeClass.at(screen),
  zoneRows: zone ? zoneRowsRegular : 0,
  queueRows: queueRows,
).fit(screen.height.toInt());

Component _chatPane({
  DropLayout<ScreenPart>? rows,
  bool mascot = false,
  bool zone = false,
  int queueRows = 0,
  void Function(ChatColumn column)? onTimeline,
  void Function(ChatColumn column)? onComposer,
  void Function(ChatColumn column, int height)? onQueue,
  void Function(ZoneFit fit)? onZone,
}) => SizeClassProvider(
  child: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: _pane.width,
      height: _pane.height,
      child: ChatPane(
        rows: rows ?? _rows(zone: zone, queueRows: queueRows),
        timeline: (column) {
          onTimeline?.call(column);
          return const Text('timeline');
        },
        queue: queueRows == 0
            ? null
            : (column) => LayoutBuilder(
                builder: (context, constraints) {
                  onQueue?.call(column, constraints.maxHeight.toInt());
                  return const Text('queue');
                },
              ),
        composer: (column, fit) {
          onComposer?.call(column);
          return Padding(
            padding: EdgeInsets.only(left: fit.fieldLeft.toDouble()),
            child: const Text('composer'),
          );
        },
        mascot: mascot
            ? SizedBox(
                width: MascotStatusIndicator.width.toDouble(),
                child: Text('m' * MascotStatusIndicator.width),
              )
            : null,
        zone: zone
            ? (fit) {
                onZone?.call(fit);
                return const Text('zone');
              }
            : null,
      ),
    ),
  ),
);

List<String> _drawn(NoctermTester tester) => screenText(tester).split('\n');

int _rowOf(NoctermTester tester, String text) =>
    _drawn(tester).indexWhere((row) => row.contains(text));

void main() {
  group('ChatPane', () {
    test('stacks the timeline, the input and the zone under gaps', () async {
      await testNocterm('pane order', size: _screen, (tester) async {
        final rows = _rows(zone: true);
        await tester.pumpComponent(_chatPane(rows: rows, zone: true));

        final timeline = _rowOf(tester, 'timeline');
        final composer = _rowOf(tester, 'composer');
        final zone = _rowOf(tester, 'zone');
        expect(timeline, rows.extentOf(ScreenPart.topGap));
        expect(
          composer,
          _pane.height.toInt() -
              rows.extentOf(ScreenPart.statusGap)! -
              rows.extentOf(ScreenPart.zoneHeader)! -
              rows.extentOf(ScreenPart.zone)! -
              rows.extentOf(ScreenPart.zoneGap)! -
              rows.extentOf(ScreenPart.input)!,
        );
        expect(zone, greaterThan(composer));
      });
    });

    test('fits the zone under the chat column', () async {
      await testNocterm('pane zone', size: _screen, (tester) async {
        ChatColumn? column;
        ZoneFit? fit;
        await tester.pumpComponent(
          _chatPane(
            zone: true,
            onTimeline: (timelineColumn) => column = timelineColumn,
            onZone: (zoneFit) => fit = zoneFit,
          ),
        );

        final expected = ZoneFit.of(
          column: column!,
          paneWidth: _pane.width.toInt(),
          sidePadding: SizeClass.at(_screen).width.sidePadding,
        );
        expect(fit!.left, expected.left);
        expect(fit!.width, expected.width);
        final row = _drawn(tester)[_rowOf(tester, 'zone')];
        expect(row.indexOf('zone'), expected.left);
      });
    });

    test('gives the queue its rows between the timeline and the input, on '
        'the same column', () async {
      await testNocterm('pane queue', size: _screen, (tester) async {
        final rows = _rows(queueRows: 3);
        ChatColumn? queueColumn;
        int? queueHeight;
        ChatColumn? timelineColumn;
        await tester.pumpComponent(
          _chatPane(
            rows: rows,
            queueRows: 3,
            onQueue: (column, height) {
              queueColumn = column;
              queueHeight = height;
            },
            onTimeline: (column) => timelineColumn = column,
          ),
        );

        final queue = _rowOf(tester, 'queue');
        expect(queue, greaterThan(_rowOf(tester, 'timeline')));
        expect(queueHeight, 3);
        expect(rows.extentOf(ScreenPart.queue), 3);
        expect(_rowOf(tester, 'composer'), queue + 3 + 1);
        expect(queueColumn, timelineColumn);
      });
    });

    test('gives the timeline and the input one column', () async {
      await testNocterm('pane column', size: _screen, (tester) async {
        ChatColumn? timelineColumn;
        ChatColumn? composerColumn;
        await tester.pumpComponent(
          _chatPane(
            onTimeline: (column) => timelineColumn = column,
            onComposer: (column) => composerColumn = column,
          ),
        );

        expect(composerColumn, timelineColumn);
        expect(timelineColumn, isNotNull);
      });
    });

    test('stands the mascot on the input rows, set in from the edge', () async {
      await testNocterm('pane mascot', size: _screen, (tester) async {
        await tester.pumpComponent(_chatPane(mascot: true));

        final row = _rowOf(tester, 'm' * MascotStatusIndicator.width);
        expect(row, _rowOf(tester, 'composer'));
        expect(
          _drawn(tester)[row].trimRight().length,
          _pane.width.toInt() - SizeClass.at(_screen).width.sidePadding,
        );
      });
    });

    test('draws only the input when one row is all there is', () async {
      const tiny = Size(20, 1);
      await testNocterm('pane one row', size: tiny, (tester) async {
        await tester.pumpComponent(
          _chatPane(rows: _rows(screen: tiny), zone: true),
        );

        expect(screenText(tester), contains('composer'));
        expect(screenText(tester), isNot(contains('timeline')));
        expect(screenText(tester), isNot(contains('zone')));
      });
    });
  });
}
