import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  final layout = ConversationLayout(
    conversationsDir: '/home/j/.bestie/conversations',
    path: p.posix,
  );

  test('a conversation is a directory under the conversations', () {
    expect(layout.conversationDir('c-1'), '/home/j/.bestie/conversations/c-1');
    expect(
      layout.imagesDir('c-1'),
      '/home/j/.bestie/conversations/c-1/.images',
    );
  });

  test('an agent is a directory under its conversation', () {
    expect(
      layout.agentDir('c-1', 'sub-1'),
      '/home/j/.bestie/conversations/c-1/sub-1',
    );
  });

  test('tool output lands under the agent that made the call', () {
    expect(
      layout.toolOutput(
        conversationId: 'c-1',
        agentId: 'sub-1',
        callId: 'call-9',
      ),
      '/home/j/.bestie/conversations/c-1/sub-1/tools/call-9',
    );
  });

  test('knows what lies under the conversations', () {
    expect(
      layout.contains('/home/j/.bestie/conversations/c-1/sub-1/tools/call-9'),
      isTrue,
    );
    expect(layout.contains('/home/j/.bestie/conversations'), isFalse);
    expect(layout.contains('/home/j/.bestie/models/x.gguf'), isFalse);
    expect(layout.contains('/home/j/.bestie/conversations/../secret'), isFalse);
  });

  test('speaks the style of the path context it is given', () {
    final windows = ConversationLayout(
      conversationsDir: r'C:\Users\j\.bestie\conversations',
      path: p.windows,
    );

    expect(
      windows.toolOutput(
        conversationId: 'c-1',
        agentId: 'primary',
        callId: 'call-1',
      ),
      r'C:\Users\j\.bestie\conversations\c-1\primary\tools\call-1',
    );
    expect(windows.contains(r'C:\Users\j\.bestie\conversations\c-1'), isTrue);
  });
}
