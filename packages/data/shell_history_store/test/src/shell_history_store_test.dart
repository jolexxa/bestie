import 'dart:convert';
import 'dart:typed_data';

import 'package:file/memory.dart';
import 'package:shell_history_store/shell_history_store.dart';
import 'package:terminal_screen/terminal_screen.dart';
import 'package:test/test.dart';

Uint8List _bytes(String text) => Uint8List.fromList(utf8.encode(text));

/// A line drawn in red, which is what plain text cannot say.
LineBytes _red(String text) {
  final writer = LineWriter();
  for (final code in text.runes) {
    writer.add(
      code,
      String.fromCharCode,
      fg: packColor(const IndexedColor(9)),
      bg: packedDefaultBg,
      attrs: CellAttrs.none,
    );
  }
  return (writer..end()).take();
}

void main() {
  late MemoryFileSystem fileSystem;
  late ShellHistoryStore store;

  setUp(() {
    fileSystem = MemoryFileSystem.test();
    store = ShellHistoryStore(
      fileSystem: fileSystem,
      workingDirectory: '/work',
    );
  });

  /// A finished recording of [lines] at [path].
  Future<void> recorded(String path, List<String> lines) async {
    final recording = await store.create(path);
    for (final line in lines) {
      recording.append(_bytes(line), Uint8List(0), weight: line.length);
    }
    await recording.close();
  }

  group('pathOf', () {
    test('spells a relative path from the working directory', () {
      expect(store.pathOf('out/call-1'), '/work/out/call-1');
    });

    test('leaves an absolute path as it is', () {
      expect(store.pathOf('/elsewhere/call-1'), '/elsewhere/call-1');
    });
  });

  group('create', () {
    test('records to a path, creating missing parents', () async {
      final recording = await store.create('out/tools/call-1')
        ..append(_bytes('one'), _bytes('pen'))
        ..append(_bytes('two'), Uint8List(0));
      await recording.close();

      expect(recording.path, '/work/out/tools/call-1');
      expect(recording.records, 2);
      expect(fileSystem.file('/work/out/tools/call-1').existsSync(), isTrue);
    });
  });

  group('open', () {
    test('reads back a recording written at the same path', () async {
      await recorded('out/call-1', ['one']);

      final records = await (await store.open('out/call-1'))!.read(0, 5);

      expect(records.single.body, _bytes('one'));
    });

    test(
      'retained pages and replays stop at the captured byte boundary',
      () async {
        const path = 'out/call';
        final writer = await store.create(path)
          ..append(_bytes('kept'), Uint8List(0), weight: 4);
        await writer.flush();
        final extent = await store.sizeOf(path);
        writer.append(_bytes('hidden'), Uint8List(0), weight: 6);
        await writer.close();

        final prefix = (await store.open(path, readableBytes: extent))!;
        expect(prefix.chars, 5);
        expect((await prefix.read(0, 9)).single.body, _bytes('kept'));
        await prefix.close();
        final replay = await store.tail(
          path,
          rows: 3,
          cols: 30,
          scrollbackBytes: 4096,
          readableBytes: extent,
        );
        expect(replay!.screen.snapshot().text.trim(), 'kept');
        expect(replay.totalLines, 1);
        final partial = (await store.open(path, readableBytes: extent! - 1))!;
        expect(partial.records, 0);
        await partial.close();
      },
    );

    test('is null when nothing is there', () async {
      expect(await store.open('out/missing'), isNull);
    });

    test('is null for a directory', () async {
      fileSystem.directory('/work/out').createSync(recursive: true);

      expect(await store.open('out'), isNull);
    });

    test('holds no records for a file that is not a recording', () async {
      fileSystem.file('/work/out/call-1')
        ..createSync(recursive: true)
        ..writeAsStringSync('plain text, not a recording at all');

      expect((await store.open('out/call-1'))!.records, 0);
    });
  });

  group('sizeOf', () {
    test('is what the recording takes on disk', () async {
      await recorded('out/call-1', ['aaaa']);

      expect(
        await store.sizeOf('out/call-1'),
        fileSystem.file('/work/out/call-1').lengthSync(),
      );
    });

    test('is null when nothing is there', () async {
      expect(await store.sizeOf('out/missing'), isNull);
    });

    test('is null for a directory', () async {
      fileSystem.directory('/work/out').createSync(recursive: true);

      expect(await store.sizeOf('out'), isNull);
    });
  });

  group('tail', () {
    test('puts a recording back on a terminal', () async {
      await recorded('out/call-1', ['aaaa', 'bbbb', 'cccc']);

      final tail = await store.tail(
        'out/call-1',
        rows: 6,
        cols: 20,
        scrollbackBytes: 1 << 20,
      );

      expect(tail!.screen.snapshot().text.trim(), 'aaaa\nbbbb\ncccc');
      expect(tail.totalLines, 3);
      expect(tail.totalChars, 'aaaa\nbbbb\ncccc\n'.length);
      expect(tail.clippedAtStart, isFalse);
    });

    test('draws only the end that fits, and says so', () async {
      await recorded('out/call-1', ['aaaa', 'bbbb', 'cccc']);

      final tail = await store.tail(
        'out/call-1',
        rows: 6,
        cols: 20,
        scrollbackBytes: 2 * lineOverheadBytes,
      );

      expect(tail!.screen.snapshot().text.trim(), 'bbbb\ncccc');
      expect(tail.totalLines, 3);
      expect(tail.clippedAtStart, isTrue);
    });

    test('draws at least one line however little fits', () async {
      await recorded('out/call-1', ['aaaa', 'bbbb']);

      final tail = await store.tail(
        'out/call-1',
        rows: 6,
        cols: 20,
        scrollbackBytes: 1,
      );

      expect(tail!.screen.snapshot().text.trim(), 'bbbb');
      expect(tail.clippedAtStart, isTrue);
    });

    test('keeps the pen beside the text', () async {
      final red = _red('in red');
      final recording = await store.create('out/call-1')
        ..append(red.text, red.pen, weight: red.units);
      await recording.close();

      final tail = await store.tail(
        'out/call-1',
        rows: 6,
        cols: 20,
        scrollbackBytes: 1 << 20,
      );

      expect(tail!.screen.cellAt(0, 0).fg, const IndexedColor(9));
    });

    test('draws an empty recording as an empty terminal', () async {
      await recorded('out/call-1', []);

      final tail = await store.tail(
        'out/call-1',
        rows: 6,
        cols: 20,
        scrollbackBytes: 1 << 20,
      );

      expect(tail!.screen.snapshot().text.trim(), isEmpty);
      expect(tail.totalLines, 0);
      expect(tail.totalChars, 0);
    });

    test('is null when nothing is there', () async {
      expect(
        await store.tail(
          'out/missing',
          rows: 6,
          cols: 20,
          scrollbackBytes: 1 << 20,
        ),
        isNull,
      );
    });

    test('is null for a directory', () async {
      fileSystem.directory('/work/out/call-1').createSync(recursive: true);

      expect(
        await store.tail(
          'out/call-1',
          rows: 6,
          cols: 20,
          scrollbackBytes: 1 << 20,
        ),
        isNull,
      );
    });
  });
}
