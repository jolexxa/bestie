import 'dart:convert';

import 'package:shell_repository/shell_repository.dart';
import 'package:terminal_screen/terminal_screen.dart';
import 'package:test/test.dart';
import 'package:vt_parser/vt_parser.dart';

/// A screen with [lines] drawn on it, holding [scrollbackBytes] of history.
Screen _screenOf(
  List<String> lines, {
  int rows = 2,
  int cols = 10,
  int scrollbackBytes = 1 << 16,
}) {
  final screen = Screen(
    rows: rows,
    cols: cols,
    scrollbackBytes: scrollbackBytes,
  );
  VtParser(sink: screen).advance(utf8.encode(lines.join('\r\n')));
  screen.flushPending();
  return screen;
}

RecordedShell _recorded(Screen screen, {bool clippedAtStart = false}) =>
    RecordedShell(
      screen: screen,
      totalLines: 4,
      totalChars: 44,
      clippedAtStart: clippedAtStart,
    );

void main() {
  const tenWide = 'abcdefghij';

  test('scrolls its own screen and takes nothing typed at it', () {
    final screen = _screenOf([tenWide, tenWide, tenWide, tenWide]);
    final recorded = _recorded(screen)..write([0x61]);

    expect(recorded.setViewOffset(1), 1);
    expect(recorded.viewOffset, 1);
    expect(screen.viewOffset, 1);
  });

  test('stops publishing once disposed', () async {
    final recorded = _recorded(_screenOf([tenWide]));

    await recorded.dispose();

    expect(await recorded.changes.isEmpty, isTrue);
    await expectLater(recorded.dispose(), completes);
  });

  test('is clipped when it was parsed from part-way in', () {
    expect(
      _recorded(_screenOf([tenWide]), clippedAtStart: true).clipped,
      isTrue,
    );
    expect(_recorded(_screenOf([tenWide])).clipped, isFalse);
  });

  test('becomes clipped when a narrower pane pushes lines off', () {
    // Scrollback for exactly two ten-wide lines; two more sit in the viewport.
    final screen = _screenOf(
      [tenWide, tenWide, tenWide, tenWide],
      scrollbackBytes: 2 * (10 * bytesPerCell + lineOverheadBytes),
    );
    final recorded = _recorded(screen);
    expect(recorded.clipped, isFalse);

    recorded.resize(rows: 2, cols: 5);

    expect(recorded.clipped, isTrue);
  });
}
