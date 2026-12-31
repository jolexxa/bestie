import 'dart:async';
import 'dart:convert';

import 'package:bestie/src/commands/chat/chat_terminal.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

class _Backend extends Mock implements TerminalBackend {}

void main() {
  late _Backend backend;
  late ChatTerminal terminal;

  setUp(() {
    backend = _Backend();
    terminal = ChatTerminal(backend);
  });

  test(
    'late frames cannot overwrite the restored shell during drain',
    () async {
      final drain = Completer<void>();
      when(backend.drainOutput).thenAnswer((_) => drain.future);
      final initial = utf8.encode('VOICE • Listening');
      final lateFrame = utf8.encode('VOICE Ending…');
      const restore = '\x1b[?1049l';

      terminal
        ..writeRawBytes(initial)
        ..writeRaw(restore)
        ..requestExit();
      final draining = terminal.drainOutput();
      terminal
        ..writeRawBytes(lateFrame)
        ..writeRaw('late update');
      drain.complete();
      await draining;
      terminal
        ..writeRawBytes(lateFrame)
        ..dispose();

      expect(terminal.status, 0);
      expect(terminal.isAvailable, isFalse);
      verifyInOrder([
        () => backend.writeRawBytes(initial),
        () => backend.writeRaw(restore),
        backend.drainOutput,
        backend.dispose,
      ]);
      verifyNoMoreInteractions(backend);
    },
  );

  test('first exit code survives subsequent close requests', () {
    terminal
      ..requestExit(70)
      ..requestExit()
      ..dispose();

    expect(terminal.status, 70);
    verify(backend.dispose).called(1);
    verifyNoMoreInteractions(backend);
  });

  test('disposal also ends output after a failed startup', () {
    terminal
      ..dispose()
      ..writeRaw('late text')
      ..writeRawBytes(utf8.encode('late frame'));

    expect(terminal.status, 0);
    verify(backend.dispose).called(1);
    verifyNoMoreInteractions(backend);
  });

  test('preserves input, resize, backpressure and cleanup', () async {
    const size = Size(80, 24);
    const input = Stream<List<int>>.empty();
    const resizes = Stream<Size>.empty();
    const shutdown = Stream<void>.empty();
    const drained = Stream<void>.empty();
    const timeout = Duration(seconds: 2);
    when(() => backend.isAvailable).thenReturn(true);
    when(() => backend.inputStream).thenAnswer((_) => input);
    when(() => backend.resizeStream).thenAnswer((_) => resizes);
    when(() => backend.shutdownStream).thenAnswer((_) => shutdown);
    when(() => backend.writeDrainedStream).thenAnswer((_) => drained);
    when(() => backend.isWriteInFlight).thenReturn(true);
    when(() => backend.supportsSize).thenReturn(true);
    when(backend.getSize).thenReturn(size);
    when(() => backend.drainOutput(timeout)).thenAnswer((_) async {});

    expect(terminal.isAvailable, isTrue);
    expect(terminal.inputStream, same(input));
    expect(terminal.resizeStream, same(resizes));
    expect(terminal.shutdownStream, same(shutdown));
    expect(terminal.isWriteInFlight, isTrue);
    expect(terminal.writeDrainedStream, same(drained));
    expect(terminal.supportsSize, isTrue);
    expect(terminal.getSize(), size);
    terminal
      ..enableRawMode()
      ..notifySizeChanged(size)
      ..disableRawMode();
    await terminal.drainOutput(timeout);

    verifyInOrder([
      backend.enableRawMode,
      () => backend.notifySizeChanged(size),
      backend.disableRawMode,
      () => backend.drainOutput(timeout),
    ]);
  });
}
