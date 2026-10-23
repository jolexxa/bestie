import 'dart:async';
import 'dart:convert';

import 'package:agentic_terminal/agentic_terminal.dart'
    hide MouseButton, MouseEvent;
import 'package:bestie_chat_view/src/workspace/shell_pane.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:blocterm/blocterm.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocterm/nocterm.dart';
import 'package:platform_repository/platform_repository.dart';
import 'package:shell_repository/shell_repository.dart';
import 'package:terminal_screen/terminal_screen.dart' as ts;
import 'package:test/test.dart';
import 'package:vt_parser/vt_parser.dart';

class _MockTerminalHost extends Mock implements TerminalHost {}

class _MockAgentTerminal extends Mock implements AgentTerminal {}

class _MockOSPlatformRepository extends Mock implements OSPlatformRepository {}

const _request = ShellSessionRequest(
  workingDirectory: '/home/cow',
  executable: '/opt/bestie/bin/brush',
  environment: {'SHELL': '/opt/bestie/bin/brush'},
  launchMode: ShellLaunchMode.interactive,
  rows: 24,
  cols: 80,
  scrollbackBytes: 10000 * 4096,
  forwardHostResize: false,
);

ts.Screen _screenWith(String input, {int rows = 4, int cols = 8}) {
  final s = ts.Screen(rows: rows, cols: cols, scrollbackBytes: 0);
  VtParser(sink: s).advance(utf8.encode(input));
  s.snapshot();
  return s;
}

_MockAgentTerminal _liveTerminal({
  ts.Screen? screen,
  Stream<void>? screenChanges,
}) {
  final terminal = _MockAgentTerminal();
  when(() => terminal.screen).thenReturn(screen ?? _screenWith('hi'));
  when(
    () => terminal.screenChanges,
  ).thenAnswer((_) => screenChanges ?? const Stream<void>.empty());
  when(() => terminal.exit).thenAnswer((_) => Completer<ProcessExit>().future);
  when(() => terminal.pid).thenAnswer((_) async => 4242);
  when(terminal.close).thenAnswer((_) async {});
  when(() => terminal.writeBytes(any())).thenReturn(null);
  when(
    () => terminal.resize(
      rows: any(named: 'rows'),
      cols: any(named: 'cols'),
    ),
  ).thenReturn(null);
  return terminal;
}

_MockTerminalHost _hostAnswering(
  Future<TerminalSpawnResult> Function() answer,
) {
  final host = _MockTerminalHost();
  when(
    () => host.spawn(
      executable: _request.executable,
      arguments: _request.arguments,
      environment: _request.environment,
      launchMode: _request.launchMode,
      rows: _request.rows,
      cols: _request.cols,
      scrollbackBytes: _request.scrollbackBytes,
      forwardHostResize: _request.forwardHostResize,
    ),
  ).thenAnswer((_) => answer());
  return host;
}

ShellSession _notSpawned() => InteractiveShell(
  id: 'shell:0',
  host: _hostAnswering(() => Completer<TerminalSpawnResult>().future),
  request: _request,
);

ShellSession _spawnedWith(_MockAgentTerminal terminal) => InteractiveShell(
  id: 'shell:0',
  host: _hostAnswering(() async => TerminalSpawnSucceeded(terminal)),
  request: _request,
);

Future<void> settle() => Future<void>.delayed(Duration.zero);

Component _themed(Component child, {OSPlatformRepository? platform}) =>
    RepositoryProvider<OSPlatformRepository>.value(
      value: platform ?? _MockOSPlatformRepository(),
      child: AppTheme(
        data: appThemeDefault,
        child: TuiTheme(
          data: appThemeDefault.tui,
          child: SizeClassProvider(child: child),
        ),
      ),
    );

const _summary = ShellSessionSummary(
  id: 'shell:1',
  title: 'zsh',
  status: ShellSessionStatus.running,
  kind: ShellSessionKind.interactive,
  workingDirectory: '/home/cow',
  pid: 4242,
);

Component _pane(
  ShellSession session, {
  bool focused = true,
  bool interactive = true,
  ShellSessionSummary? summary,
  bool lit = false,
  void Function({required bool hovered})? onHoverChanged,
  VoidCallback? onToggleInput,
  Key? key,
  double width = 12,
  double height = 6,
}) => SizedBox(
  width: width,
  height: height,
  child: ShellPane(
    key: key,
    surface: session,
    summary: summary,
    focused: focused,
    lit: lit,
    interactive: interactive,
    onHoverChanged: onHoverChanged,
    onToggleInput: onToggleInput,
  ),
);

/// The cell under the first character of [text].
Cell _cellOf(NoctermTester tester, String text) {
  final rows = tester.terminalState.getText().split('\n');
  for (var row = 0; row < rows.length; row++) {
    final column = rows[row].indexOf(text);
    if (column >= 0) return tester.terminalState.getCellAt(column, row)!;
  }
  throw StateError('no "$text" on screen');
}

/// Drags the left button along [row] from column [from] to column [to].
Future<void> _drag(
  NoctermTester tester, {
  required int row,
  required int from,
  required int to,
}) async {
  await tester.sendMouseEvent(
    MouseEvent(button: MouseButton.left, x: from, y: row, pressed: true),
  );
  await tester.sendMouseEvent(
    MouseEvent(
      button: MouseButton.left,
      x: to,
      y: row,
      pressed: true,
      isMotion: true,
      buttons: const {MouseButton.left},
    ),
  );
  await tester.sendMouseEvent(
    MouseEvent(button: MouseButton.left, x: to, y: row, pressed: false),
  );
}

void main() {
  setUpAll(() {
    registerFallbackValue(<int>[]);
  });

  group('ShellPane', () {
    test('shows a placeholder before the shell has spawned', () async {
      await testNocterm('placeholder', (tester) async {
        final session = _notSpawned();
        await tester.pumpComponent(_themed(_pane(session)));
        expect(tester.terminalState, containsText('Starting'));
        await session.dispose();
      }, size: const Size(12, 6));
    });

    test('renders the session screen inside its frame', () async {
      await testNocterm('render', (tester) async {
        final session = _spawnedWith(_liveTerminal());
        await settle();
        await tester.pumpComponent(_themed(_pane(session)));
        expect(tester.terminalState, containsText('hi'));
        // The frame is always drawn, so focus never reflows the child.
        expect(tester.terminalState.getCellAt(0, 0)?.char, '┌');
      }, size: const Size(12, 6));
    });

    test('read-only: sets its text in where a frame would', () async {
      await testNocterm('read-only inset', (tester) async {
        final session = _spawnedWith(_liveTerminal());
        await settle();
        await tester.pumpComponent(_themed(_pane(session, interactive: false)));

        final top = tester.terminalState.getText().split('\n').first;
        expect(top.indexOf('hi'), insetPadding);
      }, size: const Size(12, 6));
    });

    test('interactive: forwards decoded bytes to the session', () async {
      await testNocterm('write', (tester) async {
        final terminal = _liveTerminal();
        final session = _spawnedWith(terminal);
        await settle();
        await tester.pumpComponent(_themed(_pane(session)));

        await tester.sendRawBytes(const [0x61]); // 'a'

        verify(() => terminal.writeBytes(const [0x61])).called(1);
        await session.dispose();
      }, size: const Size(12, 6));
    });

    test('the frame lights with the keyboard and sinks without it', () async {
      await testNocterm('frame', (tester) async {
        final session = _spawnedWith(_liveTerminal());
        await settle();
        await tester.pumpComponent(_themed(_pane(session)));
        expect(
          tester.terminalState.getCellAt(0, 0)?.style.color,
          appThemeDefault.borderFocus,
        );

        await tester.pumpComponent(_themed(_pane(session, focused: false)));
        expect(
          tester.terminalState.getCellAt(0, 0)?.style.color,
          appThemeDefault.surfaceSunken,
        );
        await session.dispose();
      }, size: const Size(12, 6));
    });

    test('Ctrl+] reaches the owner, never the session', () async {
      await testNocterm('toggle', (tester) async {
        final terminal = _liveTerminal();
        final session = _spawnedWith(terminal);
        await settle();
        var toggles = 0;
        await tester.pumpComponent(
          _themed(_pane(session, onToggleInput: () => toggles++)),
        );

        await tester.sendRawBytes(const [0x1D]);

        expect(toggles, 1);
        verifyNever(() => terminal.writeBytes(any()));
        await session.dispose();
      }, size: const Size(12, 6));
    });

    test('Ctrl+] with no owner listening is still kept from the '
        'session', () async {
      await testNocterm('toggle-unowned', (tester) async {
        final terminal = _liveTerminal();
        final session = _spawnedWith(terminal);
        await settle();
        await tester.pumpComponent(_themed(_pane(session)));

        await tester.sendRawBytes(const [0x1D]);

        verifyNever(() => terminal.writeBytes(any()));
        await session.dispose();
      }, size: const Size(12, 6));
    });

    group('header', () {
      const size = Size(60, 40);

      test('names the shell, where it runs, its process and the key', () async {
        await testNocterm('header', (tester) async {
          final session = _spawnedWith(_liveTerminal());
          await settle();
          await tester.pumpComponent(
            _themed(_pane(session, summary: _summary, width: 60, height: 40)),
          );

          final rows = tester.terminalState.getText().split('\n');
          expect(rows[1], contains(' zsh '));
          expect(rows[1], contains('/home/cow'));
          expect(rows[2], contains('pid 4242'));
          expect(rows[2], endsWith('Ctrl+] or click to toggle focus  '));
          expect(_cellOf(tester, 'Ctrl+]').style.fontWeight, FontWeight.bold);
          expect(
            _cellOf(tester, 'or click').style.fontWeight,
            isNot(FontWeight.bold),
          );
          expect(rows[4], startsWith('┌'));
          expect(tester.terminalState, containsText('hi'));
          await session.dispose();
        }, size: size);
      });

      test('lights while the workspace has the keys', () async {
        await testNocterm('header-lit', (tester) async {
          final session = _spawnedWith(_liveTerminal());
          await settle();
          await tester.pumpComponent(
            _themed(_pane(session, summary: _summary, width: 60, height: 40)),
          );
          expect(
            _cellOf(tester, '/home/cow').style.backgroundColor,
            appThemeDefault.surfaceCard,
          );

          await tester.pumpComponent(
            _themed(
              _pane(
                session,
                summary: _summary,
                lit: true,
                width: 60,
                height: 40,
              ),
            ),
          );
          expect(
            _cellOf(tester, '/home/cow').style.backgroundColor,
            appThemeDefault.surfaceCardFocus,
          );
          await session.dispose();
        }, size: size);
      });

      test('a short screen keeps the title row only', () async {
        await testNocterm('header-short', (tester) async {
          final session = _spawnedWith(_liveTerminal());
          await settle();
          await tester.pumpComponent(
            _themed(_pane(session, summary: _summary, width: 60, height: 12)),
          );

          final rows = tester.terminalState.getText().split('\n');
          expect(rows[0], contains('/home/cow'));
          expect(rows[1], startsWith('┌'));
          expect(tester.terminalState, isNot(containsText('pid')));
          await session.dispose();
        }, size: const Size(60, 12));
      });

      test('a shell still waiting on its process shows no pid', () async {
        await testNocterm('header-no-pid', (tester) async {
          final session = _spawnedWith(_liveTerminal());
          await settle();
          await tester.pumpComponent(
            _themed(
              _pane(
                session,
                summary: const ShellSessionSummary(
                  id: 'shell:1',
                  title: 'zsh',
                  status: ShellSessionStatus.starting,
                  kind: ShellSessionKind.interactive,
                  workingDirectory: '/home/cow',
                ),
                width: 60,
                height: 40,
              ),
            ),
          );

          expect(tester.terminalState, isNot(containsText('pid')));
          expect(tester.terminalState, containsText('Ctrl+]'));
          await session.dispose();
        }, size: size);
      });
    });

    test('interactive: forwards a bare Esc to the session', () async {
      await testNocterm('esc', (tester) async {
        final terminal = _liveTerminal();
        final session = _spawnedWith(terminal);
        await settle();
        await tester.pumpComponent(_themed(_pane(session)));

        await tester.sendRawBytes(const [0x1B]);

        verify(() => terminal.writeBytes(const [0x1B])).called(1);
        await session.dispose();
      }, size: const Size(12, 6));
    });

    test('unfocused: keystrokes bubble unconsumed', () async {
      await testNocterm('unfocused', (tester) async {
        final terminal = _liveTerminal();
        final session = _spawnedWith(terminal);
        await settle();
        await tester.pumpComponent(_themed(_pane(session, focused: false)));

        await tester.sendRawBytes(const [0x61]);
        await tester.sendRawBytes(const [0x1B]);

        verifyNever(() => terminal.writeBytes(any()));
        await session.dispose();
      }, size: const Size(12, 6));
    });

    test('interactive: resizes the session when the pane lays out', () async {
      await testNocterm('resize', (tester) async {
        final terminal = _liveTerminal();
        final session = _spawnedWith(terminal);
        await settle();
        await tester.pumpComponent(_themed(_pane(session)));

        verify(
          () => terminal.resize(
            rows: any(named: 'rows'),
            cols: any(named: 'cols'),
          ),
        ).called(1);
        await session.dispose();
      }, size: const Size(12, 6));
    });

    test(
      'reports hover upward through onHoverChanged',
      () async {
        await testNocterm('hover', (tester) async {
          final session = _spawnedWith(_liveTerminal());
          await settle();
          final reported = <bool>[];
          await tester.pumpComponent(
            _themed(
              Row(
                children: [
                  _pane(
                    session,
                    onHoverChanged: ({required hovered}) =>
                        reported.add(hovered),
                  ),
                  const SizedBox(width: 20, height: 6),
                ],
              ),
            ),
          );

          expect(reported, <bool>[]);

          await tester.hover(5, 3);
          expect(reported, [true]);

          await tester.hover(20, 3);
          expect(reported, [true, false]);

          await session.dispose();
        }, size: const Size(32, 6));
      },
    );

    test('a pane unmounting under the cursor reports hover released', () async {
      await testNocterm('hover-unmount', (tester) async {
        final session = _spawnedWith(_liveTerminal());
        await settle();
        final reported = <bool>[];
        await tester.pumpComponent(
          _themed(
            _pane(
              session,
              onHoverChanged: ({required hovered}) => reported.add(hovered),
            ),
          ),
        );

        await tester.hover(5, 3);
        expect(reported, [true]);

        await tester.pumpComponent(
          _themed(const SizedBox(width: 12, height: 6)),
        );
        expect(reported, [true, false]);

        await session.dispose();
      }, size: const Size(12, 6));
    });

    test('read-only: never wires input to the session', () async {
      await testNocterm('read-only', (tester) async {
        final terminal = _liveTerminal();
        final session = _spawnedWith(terminal);
        await settle();
        await tester.pumpComponent(_themed(_pane(session, interactive: false)));

        await tester.sendRawBytes(const [0x61]);

        verifyNever(() => terminal.writeBytes(any()));
        await session.dispose();
      }, size: const Size(12, 6));
    });

    test(
      'interactive: copies a completed selection to the clipboard',
      () async {
        await testNocterm('copy-interactive', (tester) async {
          final session = _spawnedWith(
            _liveTerminal(screen: _screenWith('abc')),
          );
          await settle();
          final platform = _MockOSPlatformRepository();
          when(() => platform.copyToClipboard(any())).thenAnswer((_) async {});
          await tester.pumpComponent(
            _themed(_pane(session), platform: platform),
          );

          await _drag(tester, row: 1, from: 1, to: 3);

          verify(() => platform.copyToClipboard(any())).called(1);
          await session.dispose();
        }, size: const Size(12, 6));
      },
    );

    test('read-only: copies a completed selection to the clipboard', () async {
      await testNocterm('copy-readonly', (tester) async {
        final session = _spawnedWith(_liveTerminal(screen: _screenWith('abc')));
        await settle();
        final platform = _MockOSPlatformRepository();
        when(() => platform.copyToClipboard(any())).thenAnswer((_) async {});
        await tester.pumpComponent(
          _themed(_pane(session, interactive: false), platform: platform),
        );

        await _drag(tester, row: 0, from: 1, to: 3);

        verify(() => platform.copyToClipboard(any())).called(1);
        await session.dispose();
      }, size: const Size(12, 6));
    });

    test('rebuilds when the session repaints', () async {
      await testNocterm('repaint', (tester) async {
        final changes = StreamController<void>.broadcast();
        final screen = _screenWith('hi');
        final session = _spawnedWith(
          _liveTerminal(screen: screen, screenChanges: changes.stream),
        );
        await settle();
        await tester.pumpComponent(_themed(_pane(session)));

        VtParser(sink: screen).advance(utf8.encode('\r\nmore'));
        changes.add(null);
        await tester.pump();

        expect(tester.terminalState, containsText('more'));

        await changes.close();
        await session.dispose();
      }, size: const Size(12, 6));
    });

    test('disposes cleanly when unmounted', () async {
      await testNocterm('dispose', (tester) async {
        final session = _spawnedWith(_liveTerminal());
        await settle();
        await tester.pumpComponent(_themed(_pane(session)));
        await tester.pumpComponent(
          _themed(const SizedBox(width: 12, height: 6)),
        );
        await session.dispose();
      }, size: const Size(12, 6));
    });
  });

  group('ShellPane.window', () {
    Component window(ShellSession session, {int rows = 3}) => _themed(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShellPane.window(surface: session, rows: rows),
          const Text('after'),
        ],
      ),
    );

    String lines(int count) =>
        [for (var line = 1; line <= count; line++) 'l$line\r\n'].join();

    test('says it is starting until the shell is up', () async {
      await testNocterm('window spawning', (tester) async {
        final session = _notSpawned();
        await tester.pumpComponent(window(session));

        final rows = tester.terminalState
            .getText()
            .split('\n')
            .map((row) => row.trimRight())
            .toList();
        expect(rows[0], 'Starting…');
        expect(rows[1], 'after');
        await session.dispose();
      }, size: const Size(12, 6));
    });

    test('is as tall as the cursor has reached, up to its rows', () async {
      await testNocterm('window grows', (tester) async {
        final terminal = _liveTerminal(
          screen: _screenWith('l1\r\nl2', rows: 24, cols: 12),
        );
        final session = _spawnedWith(terminal);
        await settle();
        await tester.pumpComponent(window(session));

        final rows = tester.terminalState
            .getText()
            .split('\n')
            .map((row) => row.trimRight())
            .toList();
        expect(rows.sublist(0, 3), ['l1', 'l2', 'after']);
        await session.dispose();
      }, size: const Size(12, 6));
    });

    test('shows the last rows up to the cursor', () async {
      await testNocterm('window tail', (tester) async {
        final terminal = _liveTerminal(
          screen: _screenWith(lines(6), rows: 24, cols: 12),
        );
        final session = _spawnedWith(terminal);
        await settle();
        await tester.pumpComponent(window(session));

        final rows = tester.terminalState
            .getText()
            .split('\n')
            .map((row) => row.trimRight())
            .toList();
        expect(rows.sublist(0, 4), ['l5', 'l6', '', 'after']);
        expect(
          tester.terminalState.getCellAt(0, 0)!.style.backgroundColor,
          appThemeDefault.surfaceSunken,
        );
        await session.dispose();
      }, size: const Size(12, 6));
    });

    test('reads the live screen however the viewer scrolled it', () async {
      await testNocterm('window live', (tester) async {
        final screen = _screenWith(lines(8), cols: 12)..setViewOffset(3);
        final terminal = _liveTerminal(screen: screen);
        final session = _spawnedWith(terminal);
        await settle();
        await tester.pumpComponent(window(session));

        final rows = tester.terminalState
            .getText()
            .split('\n')
            .map((row) => row.trimRight())
            .toList();
        expect(rows.sublist(0, 3), ['l7', 'l8', '']);
        await session.dispose();
      }, size: const Size(12, 6));
    });

    test('leaves the shell alone while covered', () async {
      await testNocterm('window covered', (tester) async {
        final terminal = _liveTerminal(
          screen: _screenWith('wide output here', rows: 24, cols: 80),
        );
        final session = _spawnedWith(terminal);
        await settle();
        await tester.pumpComponent(
          Covered(covered: true, child: window(session)),
        );
        await tester.pump();

        verifyNever(
          () => terminal.resize(
            rows: any(named: 'rows'),
            cols: any(named: 'cols'),
          ),
        );
        await session.dispose();
      }, size: const Size(12, 6));
    });

    test('fits the shell to its width, keeping its rows', () async {
      await testNocterm('window fits', (tester) async {
        final terminal = _liveTerminal(
          screen: _screenWith('wide output here', rows: 24, cols: 80),
        );
        final session = _spawnedWith(terminal);
        await settle();
        await tester.pumpComponent(window(session));
        await tester.pump();

        verify(() => terminal.resize(rows: 24, cols: 12)).called(1);
        await session.dispose();
      }, size: const Size(12, 6));
    });
  });
}
