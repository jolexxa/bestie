import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:file/memory.dart';
import 'package:test/test.dart';
import 'package:tool_output_store/tool_output_store.dart';

void main() {
  late MemoryFileSystem fileSystem;
  late ToolOutputStore store;
  late String record;

  setUp(() {
    fileSystem = MemoryFileSystem.test();
    final layout = ConversationLayout(
      conversationsDir: '/conversations',
      path: fileSystem.path,
    );
    store = ToolOutputStore(fileSystem: fileSystem, layout: layout);
    record = layout.toolOutput(
      conversationId: 'c-1',
      agentId: 'sub-1',
      callId: 'call-9',
    );
  });

  test('measures and reads back what a call left', () async {
    fileSystem.file(record)
      ..createSync(recursive: true)
      ..writeAsStringSync('héllo');

    expect(await store.sizeOf(record), 6);
    expect(await store.textOf(record), 'héllo');
  });

  test('has nothing for a call that left nothing', () async {
    expect(await store.sizeOf(record), isNull);
    expect(await store.textOf(record), isNull);
  });

  test('has nothing for a directory', () async {
    fileSystem.directory(record).createSync(recursive: true);

    expect(await store.sizeOf(record), isNull);
    expect(await store.textOf(record), isNull);
  });

  test('reads nothing outside the conversations', () async {
    fileSystem.file('/secret')
      ..createSync()
      ..writeAsStringSync('nope');

    expect(await store.sizeOf('/secret'), isNull);
    expect(await store.textOf('/secret'), isNull);
  });
}
