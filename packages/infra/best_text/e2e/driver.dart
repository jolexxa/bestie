// Drives the sample app under a real PTY from the shell, printing the
// screen after every step so a scenario can be watched or replayed.
//
//   dart run e2e/driver.dart [--cols 80] [--rows 24] <step>...
//   dart run e2e/driver.dart open fixtures/prose.md type "hi" key ctrl+z screen
//   dart run e2e/driver.dart script e2e/scenarios/undo_typing.txt
//
// Steps: open <path> [--indent] [--resolve] [--ai] [--detect]
// [--grammar <name>] [--lines N], type <text> one key at a time,
// write <text> in one read as a terminal that does not bracket pastes would,
// paste <text> bracketed, key <name>,
// mouse <col> <row> <click [n] | press | drag | release> with optional
// shift+, alt+ or ctrl+ prefixes on the action,
// wheel <col> <row> <up | down>, wait <text>, sleep <ms>, expect <text>,
// expect-not <text>, expect-fg <text> <r,g,b | default>, color <text>,
// cursor <col> <row> | shown | hidden, screen, script <file>.
import 'dart:io';

import 'package:agentic_terminal/agentic_terminal.dart';
import 'package:posix_spawner/test_support.dart';
import 'package:process_host_posix/process_host_posix.dart';

Future<void> main(List<String> args) async {
  final spawner = await const RepoSpawnerLocator().locate();
  if (spawner == null) {
    stderr.writeln(
      'spawner binary not found; run `dart run melos run build:spawner`',
    );
    exitCode = 2;
    return;
  }
  final driver = _Driver(
    ProcessHostTerminalHost(PosixProcessHost(spawnerBinaryPath: spawner)),
  );
  try {
    await driver.run(_Steps.parse(args));
  } on _StepFailed catch (failure) {
    stdout.writeln('FAIL ${failure.message}');
    exitCode = 1;
  } finally {
    await driver.close();
  }
}

/// A scenario step that did not hold.
final class _StepFailed implements Exception {
  const _StepFailed(this.message);

  final String message;
}

/// The words of a command line, consumed left to right.
/// The flags an open step forwards to the sample app, and which of them
/// take a value.
const _openFlags = {
  '--indent',
  '--resolve',
  '--ai',
  '--detect',
  '--grammar',
  '--lines',
};
const _valuedFlags = {'--grammar', '--lines'};

final class _Steps {
  _Steps(this.words);

  factory _Steps.parse(List<String> args) => _Steps(List.of(args));

  /// A scenario file: one step per line, blank lines and `#` comments
  /// skipped, quoted arguments allowed with `\n` for a newline inside them.
  factory _Steps.fromFile(String path) => _Steps([
    for (final line in File(path).readAsLinesSync())
      if (line.trim().isNotEmpty && !line.trimLeft().startsWith('#'))
        ..._split(line),
  ]);

  final List<String> words;
  var _index = 0;

  bool get hasMore => _index < words.length;

  String next() => words[_index++];

  String? peek() => hasMore ? words[_index] : null;

  static List<String> _split(String line) {
    final out = <String>[];
    final buffer = StringBuffer();
    String? quote;
    var escaped = false;
    for (final char in line.split('')) {
      if (quote != null) {
        if (escaped) {
          buffer.write(char == 'n' ? '\n' : char);
          escaped = false;
        } else if (char == r'\') {
          escaped = true;
        } else if (char == quote) {
          quote = null;
        } else {
          buffer.write(char);
        }
      } else if (char == '"' || char == "'") {
        quote = char;
      } else if (char == ' ') {
        if (buffer.isNotEmpty) {
          out.add(buffer.toString());
          buffer.clear();
        }
      } else {
        buffer.write(char);
      }
    }
    if (buffer.isNotEmpty) out.add(buffer.toString());
    return out;
  }
}

final class _Driver {
  _Driver(this._host);

  final TerminalHost _host;
  AgentTerminal? _terminal;
  var _cols = 80;
  var _rows = 24;

  Future<void> run(_Steps steps) async {
    while (steps.hasMore) {
      final step = steps.next();
      switch (step) {
        case '--cols':
          _cols = int.parse(steps.next());
          continue;
        case '--rows':
          _rows = int.parse(steps.next());
          continue;
        case 'open':
          await _open(steps);
        case 'type':
          await _type(steps.next());
        case 'paste':
          await _edit('\x1b[200~${steps.next()}\x1b[201~');
        case 'write':
          await _edit(steps.next());
        case 'color':
          await _settle();
          stdout.writeln(_colorOf(steps.next()));
        case 'key':
          _term.writeString(_keySequence(steps.next()));
        case 'mouse':
          _mouse(steps);
        case 'wheel':
          _wheel(steps);
        case 'wait':
          await _term.waitForText(
            steps.next(),
            timeout: const Duration(seconds: 5),
          );
        case 'expect':
          await _expect(steps.next(), present: true);
        case 'expect-not':
          await _expect(steps.next(), present: false);
        case 'expect-fg':
          await _expectForeground(steps.next(), steps.next());
        case 'cursor':
          await _expectCursor(steps);
        case 'sleep':
          await Future<void>.delayed(
            Duration(milliseconds: int.parse(steps.next())),
          );
        case 'screen':
          break;
        case 'script':
          await run(_Steps.fromFile(steps.next()));
          continue;
        default:
          throw _StepFailed('unknown step "$step"');
      }
      await _settle();
      stdout
        ..writeln('--- $step')
        ..writeln(_frame());
    }
  }

  Future<void> close() async {
    await _terminal?.close();
  }

  AgentTerminal get _term =>
      _terminal ?? (throw const _StepFailed('open a fixture first'));

  /// Wait for the editor to acknowledge each edit so the PTY cannot
  /// coalesce multiple keystrokes into a paste.
  Future<void> _edit(String input) async {
    final before = _version(_term.snapshot());
    if (before == null) throw const _StepFailed('missing editor version');
    _term.writeString(input);
    await _term.waitFor(
      (screen) => (_version(screen) ?? before) > before,
      timeout: const Duration(seconds: 5),
    );
  }

  static final _status = RegExp(r'sel \d+\.\.\d+ v(\d+) copied ');

  static int? _version(ScreenSnapshot screen) {
    final match = _status.firstMatch(screen.text);
    return match == null ? null : int.parse(match[1]!);
  }

  Future<void> _type(String text) async {
    for (final character in text.split('')) {
      await _edit(character);
    }
  }

  Future<void> _open(_Steps steps) async {
    await _terminal?.close();
    final arguments = ['run', 'e2e/app.dart', '--open', steps.next()];
    while (_openFlags.contains(steps.peek())) {
      final flag = steps.next();
      arguments.add(flag);
      if (_valuedFlags.contains(flag)) arguments.add(steps.next());
    }
    _terminal = switch (await _host.spawn(
      rows: _rows,
      cols: _cols,
      scrollbackBytes: 0,
      environment: {...Platform.environment, 'NOCTERM_TRUECOLOR': '1'},
      executable: Platform.resolvedExecutable,
      arguments: arguments,
      launchMode: ShellLaunchMode.raw,
      forwardHostResize: false,
    )) {
      TerminalSpawnSucceeded(:final terminal) => terminal,
      TerminalSpawnFailed(:final failure) => throw _StepFailed(
        'spawn: $failure',
      ),
    };
    await _term.waitForText('sel ', timeout: const Duration(seconds: 60));
  }

  void _mouse(_Steps steps) {
    final col = int.parse(steps.next());
    final row = int.parse(steps.next());
    final parts = steps.next().split('+');
    final held = parts.sublist(0, parts.length - 1).toSet();
    final modifiers =
        (held.contains('shift') ? 4 : 0) +
        (held.contains('alt') ? 8 : 0) +
        (held.contains('ctrl') ? 16 : 0);
    switch (parts.last) {
      case 'click':
        final count = int.tryParse(steps.peek() ?? '') ?? 1;
        if (count > 1) steps.next();
        for (var click = 0; click < count; click++) {
          _term.writeString(
            '${_sgr(modifiers, col, row)}M${_sgr(modifiers, col, row)}m',
          );
        }
      case 'press':
        _term.writeString('${_sgr(modifiers, col, row)}M');
      case 'drag':
        _term.writeString('${_sgr(32 + modifiers, col, row)}M');
      case 'release':
        _term.writeString('${_sgr(modifiers, col, row)}m');
      case final other:
        throw _StepFailed('unknown mouse action "$other"');
    }
  }

  void _wheel(_Steps steps) {
    final col = int.parse(steps.next());
    final row = int.parse(steps.next());
    final button = switch (steps.next()) {
      'up' => 64,
      'down' => 65,
      final other => throw _StepFailed('unknown wheel direction "$other"'),
    };
    _term.writeString('${_sgr(button, col, row)}M');
  }

  /// An SGR mouse report for [button] at the zero-based [col] and [row].
  static String _sgr(int button, int col, int row) =>
      '\x1b[<$button;${col + 1};${row + 1}';

  Future<void> _expect(String text, {required bool present}) async {
    final found = await _settle();
    if (found.contains(text) != present) {
      throw _StepFailed(
        '${present ? 'missing' : 'unexpected'} "$text" on screen:\n$found',
      );
    }
  }

  /// The first cell of [text] on screen, or null when it is not there.
  CellData? _cellOf(String text) {
    final snapshot = _term.snapshot();
    for (final (row, line) in snapshot.text.split('\n').indexed) {
      final col = line.indexOf(text);
      if (col >= 0) return snapshot.grid[row][col];
    }
    return null;
  }

  String _colorOf(String text) => switch (_cellOf(text)) {
    null => '$text not on screen',
    final cell => '$text: fg ${cell.fg} bg ${cell.bg}',
  };

  /// Fails unless the first cell of [text] is painted in the foreground
  /// [expected], written as `r,g,b` or `default`.
  Future<void> _expectForeground(String text, String expected) async {
    await _settle();
    final matches = switch (_cellOf(text)?.fg) {
      DefaultForeground() => expected == 'default',
      RgbColor(:final r, :final g, :final b) => expected == '$r,$g,$b',
      _ => false,
    };
    if (matches) return;
    throw _StepFailed('expected "$text" in $expected, got ${_colorOf(text)}');
  }

  /// Fails unless the terminal cursor is `shown`, `hidden`, or shown at
  /// the zero-based `<col> <row>`.
  Future<void> _expectCursor(_Steps steps) async {
    await _settle();
    final cursor = _term.snapshot().cursor;
    final where =
        '${cursor.visible ? 'shown' : 'hidden'} at '
        '${cursor.col} ${cursor.row}';
    final holds = switch (steps.next()) {
      'shown' => cursor.visible,
      'hidden' => !cursor.visible,
      final col =>
        cursor.visible &&
            cursor.col == int.parse(col) &&
            cursor.row == int.parse(steps.next()),
    };
    if (!holds) throw _StepFailed('cursor is $where');
  }

  /// Waits for the screen to stop changing, then returns its text.
  Future<String> _settle() async {
    var last = _term.snapshot().text;
    for (var quiet = 0; quiet < 3;) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final now = _term.snapshot().text;
      quiet = now == last ? quiet + 1 : 0;
      last = now;
    }
    return last;
  }

  String _frame() {
    final lines = _term.snapshot().text.split('\n');
    final bar = '+${'-' * _cols}+';
    return [
      bar,
      for (final line in lines) '|${line.padRight(_cols)}|',
      bar,
    ].join('\n');
  }
}

/// The bytes a terminal sends for a key name such as `enter`, `ctrl+z`,
/// `shift+left` or `alt+backspace`. A modified letter goes as a kitty
/// keyboard report, the way a terminal that supports the protocol sends
/// it, so the line discipline never sees it; `linefeed` is the bare byte
/// a terminal without the protocol sends for Ctrl+J.
String _keySequence(String name) {
  final parts = name.toLowerCase().split('+');
  final key = parts.last;
  final modifiers = parts.sublist(0, parts.length - 1).toSet();
  final modifier =
      1 +
      (modifiers.contains('shift') ? 1 : 0) +
      (modifiers.contains('alt') ? 2 : 0) +
      (modifiers.contains('ctrl') ? 4 : 0);
  String csi(String code, String suffix) => modifier == 1
      ? '\x1b[$code$suffix'
      : '\x1b[${code == '' ? '1' : code};$modifier$suffix';
  String tilde(String code) =>
      modifier == 1 ? '\x1b[$code~' : '\x1b[$code;$modifier~';
  return switch (key) {
    'enter' => '\r',
    'linefeed' => '\n',
    'tab' => modifiers.contains('shift') ? '\x1b[Z' : '\t',
    'escape' => '\x1b',
    'backspace' => modifiers.contains('alt') ? '\x1b\x7f' : '\x7f',
    'delete' => tilde('3'),
    'up' => csi('', 'A'),
    'down' => csi('', 'B'),
    'right' => csi('', 'C'),
    'left' => csi('', 'D'),
    'home' => csi('', 'H'),
    'end' => csi('', 'F'),
    'pageup' => tilde('5'),
    'pagedown' => tilde('6'),
    'space' => ' ',
    _ when modifier > 1 && key.length == 1 =>
      '\x1b[${key.codeUnitAt(0)};${modifier}u',
    _ => throw _StepFailed('unknown key "$name"'),
  };
}
