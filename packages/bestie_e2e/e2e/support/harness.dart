import 'dart:io';
import 'dart:math';

import 'package:agentic_terminal/agentic_terminal.dart';
import 'package:test/test.dart';

import 'provider.dart';
import 'sandbox.dart';

void bestieTest<T extends TestProvider>(
  String description,
  Future<void> Function(BestieApp app, T provider) body, {
  required T provider,
  required List<String> tags,
}) {
  test(description, () async {
    final sandbox = await Sandbox.create(provider);
    final terminal = await sandbox.launch();
    addTearDown(terminal.close);
    final app = BestieApp(terminal);
    try {
      final startup = await Future.any<Object>([
        terminal.waitForText(
          provider.displayName,
          timeout: const Duration(minutes: 2),
        ),
        terminal.exit,
      ]);
      if (startup is ProcessExit) {
        fail(
          'Startup exited: $startup. '
          'For missing native dependencies run dart run melos run setup.',
        );
      }
      await app.see('Message bestie');
      await body(app, provider);
      terminal.sendKey(TerminalKey.ctrlC);
      final status = await terminal.exit.timeout(const Duration(seconds: 15));
      expect(status, isA<ProcessExited>().having((s) => s.code, 'exit', 0));
    } on Object {
      printOnFailure(app.frame);
      rethrow;
    }
  }, tags: ['e2e', provider.tag, ...tags]);
}

final class BestieApp {
  BestieApp(this._terminal);

  final AgentTerminal _terminal;

  String get frame => _terminal.snapshot().text;

  void _check() {
    final screen = frame;
    if (screen.contains('y Allow') ||
        screen.contains('Asked by:') ||
        screen.contains('set up the sandbox?')) {
      fail('Unexpected approval request. Aborting without consent.');
    }
  }

  Future<void> see(
    String text, {
    Duration timeout = const Duration(seconds: 8),
  }) async {
    printOnFailure('Wait for "$text"');
    await _terminal.waitForText(text, timeout: timeout);
    _check();
  }

  Future<void> composer(String text) async {
    printOnFailure('Composer "$text"');
    final field = RegExp(r'YOU\s+' + RegExp.escape(text) + r'(?![\w])');
    await _terminal.waitForRegex(field, timeout: const Duration(seconds: 8));
    _check();
  }

  Future<void> submit(String text) async {
    await see('Message bestie');
    paste(text);
    await composer(text);
    key(TerminalKey.enter);
  }

  Future<void> rewindLatest(String message) async {
    await see('Message bestie');
    key(TerminalKey.escape);
    // Two separate keystrokes inside the double-Escape interval.
    await Future<void>.delayed(const Duration(milliseconds: 110));
    key(TerminalKey.escape);
    await see('Enter Rewind');
    key(TerminalKey.enter);
    await composer(message);
  }

  void paste(String text) {
    _check();
    printOnFailure('Paste "$text"');
    _terminal.writeString('\x1b[200~$text\x1b[201~');
  }

  void key(TerminalKey key) {
    _check();
    printOnFailure('Key ${key.name}');
    _terminal.sendKey(key);
  }

  void resize(int cols, int rows) {
    _check();
    printOnFailure('Resize ${cols}x$rows');
    _terminal.resize(rows: rows, cols: cols);
  }
}

void fuzzTest(
  String description,
  Future<void> Function(BestieApp app, Random random, int steps) body, {
  required TestProvider provider,
  required String flow,
}) {
  final seed = _setting('SEED', 42, max: 2147483647);
  final steps = _setting('STEPS', 24, max: 500);
  bestieTest(
    '$description (seed $seed, $steps steps)',
    (app, _) => body(app, Random(seed), steps),
    provider: provider,
    tags: [flow, 'fuzz'],
  );
}

int _setting(String key, int fallback, {required int max}) {
  final value = Platform.environment['BESTIE_E2E_$key'];
  if (value == null) return fallback;
  final number = int.tryParse(value);
  if (number == null || number < 1 || number > max) {
    fail('Expected BESTIE_E2E_$key in 1..$max.');
  }
  return number;
}
