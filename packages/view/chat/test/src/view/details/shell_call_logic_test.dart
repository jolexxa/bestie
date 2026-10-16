import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:bestie_chat_view/src/view/details/state/shell_call_cubit.dart';
import 'package:bestie_chat_view/src/view/details/state/shell_call_output.dart';
import 'package:bestie_chat_view/src/view/details/state/shell_call_state.dart';
import 'package:bestie_shell_use_case/bestie_shell_use_case.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shell_repository/shell_repository.dart';
import 'package:terminal_screen/terminal_screen.dart';
import 'package:test/test.dart';

class _MockShellUseCase extends Mock implements ShellUseCase {}

class _MockSurface extends Mock implements TerminalSurface {}

/// A parsed replay of [text], ready to draw — what the domain hands back once
/// it has read and parsed a record off the main isolate.
ShellCallReplay _replay(String text, {bool clipped = false}) {
  final bytes = Uint8List.fromList(utf8.encode(text));
  return ShellCallReplay(
    RecordedShell(
      screen: Screen.fromAnsi(bytes, rows: 24, cols: 80, scrollbackBytes: 0),
      totalLines: 1,
      totalChars: text.length,
      clippedAtStart: clipped,
    ),
  );
}

void main() {
  late _MockShellUseCase shell;
  late StreamController<ShellCallAttachment> attachments;
  late ShellCallLogic logic;

  setUp(() {
    shell = _MockShellUseCase();
    attachments = StreamController<ShellCallAttachment>.broadcast();
    when(
      () => shell.watchShell('tc1', agentId: 'primary'),
    ).thenAnswer((_) => attachments.stream);
    logic = ShellCallLogic(
      shell: shell,
      toolCallId: 'tc1',
      agentId: 'primary',
    );
  });

  tearDown(() async {
    logic.stop();
    await attachments.close();
  });

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('holds nothing until the call has something to show', () {
    expect(logic.start(), isA<ShellCallEmpty>());
  });

  test('draws the live shell while the call holds one', () async {
    logic.start();
    final session = _MockSurface();

    attachments.add(ShellCallLive(session));
    await settle();

    final state = logic.value;
    expect(state, isA<ShellCallAttached>());
    expect((state as ShellCallAttached).surface, same(session));
    expect(state.isLive, isTrue);
  });

  // The whole point of keeping the pen beside the text: a call that finished
  // still has something to show, and it is a terminal, not a wall of text.
  test('draws the record it left once the shell is gone', () async {
    logic.start();
    attachments.add(ShellCallLive(_MockSurface()));
    await settle();

    attachments.add(const ShellCallReading(bytes: 12));
    await settle();
    attachments.add(_replay('hello'));
    await settle();

    final state = logic.value;
    expect(state, isA<ShellCallAttached>());
    expect((state as ShellCallAttached).isLive, isFalse);
    expect(state.surface.screen?.selectionLines(), ['hello']);
    expect(state.surface.exited, isTrue);
  });

  // The terminal's chrome has to be on screen at its final size while the read
  // is in flight.
  test('shows the terminal chrome while the record is read', () async {
    logic.start();

    attachments.add(const ShellCallReading(bytes: 12));
    await settle();

    expect(logic.value, isA<ShellCallPending>());
    expect((logic.value as ShellCallPending).bytes, 12);
  });

  test('a record that grows while it is read repaints', () async {
    logic.start();
    attachments.add(const ShellCallReading(bytes: 12));
    await settle();

    final binding = logic.bind();
    var changes = 0;
    binding.onOutput<AttachmentChanged>((_) => changes++);

    attachments.add(const ShellCallReading(bytes: 12));
    await settle();
    expect(changes, 0);

    attachments.add(const ShellCallReading(bytes: 24));
    await settle();
    expect(changes, 1);
    expect((logic.value as ShellCallPending).bytes, 24);
    binding.dispose();
  });

  // The parse happens off-isolate in the domain; the logic simply adopts the
  // ready surface, keyed so the pane follows that one object.
  test('adopts the parsed replay surface once it arrives', () async {
    logic.start();
    attachments.add(const ShellCallReading(bytes: 12));
    await settle();
    final replay = _replay('done');
    attachments.add(replay);
    await settle();

    final state = logic.value as ShellCallAttached;
    expect(state.surface, same(replay.surface));
    expect(state.surface.screen?.selectionLines(), ['done']);
  });

  test("carries the record's facts beside its terminal", () async {
    logic.start();
    final replay = _replay('hello', clipped: true);
    attachments.add(replay);
    await settle();

    final state = logic.value as ShellCallAttached;
    expect(state.replay, same(replay.surface));
    expect(state.replay!.clipped, isTrue);
    expect(state.replay!.totalChars, 5);
  });

  test('has no record facts while the shell itself is drawn', () async {
    logic.start();
    attachments.add(ShellCallLive(_MockSurface()));
    await settle();

    expect((logic.value as ShellCallAttached).replay, isNull);
  });

  // The use case keeps replays warm for the next look; a view letting go of
  // one must not take it from everyone else.
  test('leaves the replay to its owner when stopped', () async {
    logic.start();
    final replay = _replay('kept');
    attachments.add(replay);
    await settle();
    final changed = replay.surface.changes.first;

    logic.stop();
    replay.surface.resize(rows: 10, cols: 10);

    await expectLater(changed, completes);
  });

  test('holds nothing for a call that left no record', () async {
    logic.start();
    attachments.add(ShellCallLive(_MockSurface()));
    await settle();

    attachments.add(const ShellCallNone());
    await settle();

    expect(logic.value, isA<ShellCallEmpty>());
  });

  // A live shell is ahead of anything on disk, so it wins.
  test('drops a replay when a live shell arrives', () async {
    logic.start();
    attachments.add(_replay('old'));
    await settle();
    expect(logic.value, isA<ShellCallAttached>());

    final session = _MockSurface();
    attachments.add(ShellCallLive(session));
    await settle();

    expect((logic.value as ShellCallAttached).surface, same(session));
  });

  // Republishing the same session is not a change and must not churn the
  // surface holding a live terminal.
  test('republishing the same shell changes nothing', () async {
    logic.start();
    final session = _MockSurface();
    attachments.add(ShellCallLive(session));
    await settle();

    final binding = logic.bind();
    var changes = 0;
    binding.onOutput<AttachmentChanged>((_) => changes++);

    attachments.add(ShellCallLive(session));
    await settle();

    expect(changes, 0);
    binding.dispose();
  });

  test('stops following once stopped', () async {
    logic.start();
    final binding = logic.bind();
    var changes = 0;
    binding.onOutput<AttachmentChanged>((_) => changes++);

    logic.stop();
    attachments.add(ShellCallLive(_MockSurface()));
    await settle();

    expect(changes, 0);
    binding.dispose();
  });
}
