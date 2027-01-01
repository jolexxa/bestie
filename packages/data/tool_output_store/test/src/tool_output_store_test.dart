import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:file/file.dart';
import 'package:file/memory.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';
import 'package:tool_output_store/tool_output_store.dart';

class _Storage extends Mock implements FileSystem {}

void main() {
  late MemoryFileSystem fileSystem;
  late ToolOutputStore store;
  late ConversationLayout layout;
  late String record;

  setUp(() {
    fileSystem = MemoryFileSystem.test();
    layout = ConversationLayout(
      conversationsDir: '/conversations',
      path: fileSystem.path,
    );
    store = ToolOutputStore(fileSystem: fileSystem, layout: layout);
    record = layout.toolOutput(
      const ToolCallIdentity(
        conversationId: 'c-1',
        agentId: 'sub-1',
        responseId: 'r',
        callId: 'call-9',
      ),
    );
  });

  test('measures and reads back what a call left', () async {
    fileSystem.file(record)
      ..createSync(recursive: true)
      ..writeAsStringSync('héllo');

    expect(await store.sizeOf(record), 6);
    expect(await store.textOf(record, readableBytes: 6), 'héllo');
  });

  test('reads the captured extent and rejects truncated utf8', () async {
    fileSystem.file(record)
      ..createSync(recursive: true)
      ..writeAsStringSync('héllo late content');
    expect(await store.textOf(record, readableBytes: 6), 'héllo');
    expect(await store.textOf(record, readableBytes: 2), isNull);
    expect(await store.textOf(record, readableBytes: 99), isNull);
    expect(await store.textOf(record, readableBytes: -1), isNull);
  });

  test('has nothing for a call that left nothing', () async {
    expect(await store.sizeOf(record), isNull);
    expect(await store.textOf(record, readableBytes: 6), isNull);
  });

  test('an inaccessible record cannot supply a readable extent', () async {
    final storage = _Storage();
    when(() => storage.file(record)).thenReturn(fileSystem.file(record));
    when(
      () => storage.typeSync(record, followLinks: false),
    ).thenThrow(FileSystemException('Access denied', record));
    final restricted = ToolOutputStore(fileSystem: storage, layout: layout);
    expect(await restricted.sizeOf(record), isNull);
  });

  test('has nothing for a directory', () async {
    fileSystem.directory(record).createSync(recursive: true);

    expect(await store.sizeOf(record), isNull);
    expect(await store.textOf(record, readableBytes: 6), isNull);
  });

  test('rejects links to records and linked parent directories', () async {
    fileSystem.file('/elsewhere/output')
      ..createSync(recursive: true)
      ..writeAsStringSync('secret');
    fileSystem.link(record).createSync('/elsewhere/output', recursive: true);
    expect(await store.sizeOf(record), isNull);
    fileSystem.file(record).parent.deleteSync(recursive: true);
    fileSystem
        .link(fileSystem.file(record).parent.path)
        .createSync('/elsewhere');
    expect(await store.textOf(record, readableBytes: 6), isNull);
  });

  test('reads nothing outside the conversations', () async {
    fileSystem.file('/secret')
      ..createSync()
      ..writeAsStringSync('nope');

    expect(await store.sizeOf('/secret'), isNull);
    expect(await store.textOf('/secret', readableBytes: 6), isNull);
  });
}
