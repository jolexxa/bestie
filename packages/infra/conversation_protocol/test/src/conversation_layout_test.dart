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
      '/home/j/.bestie/conversations/c-1/images',
    );
  });

  test('tool output lands under the agent that made the call', () {
    expect(
      layout.toolOutput(
        const ToolCallIdentity(
          conversationId: 'c-1',
          agentId: 'sub-1',
          responseId: 'r',
          callId: 'call-9',
        ),
      ),
      '/home/j/.bestie/conversations/c-1/agents/sub-1/r/tools/call-9/output',
    );
  });

  test('each scope stays inside one path segment', () {
    const origin = ToolCallIdentity(
      conversationId: 'c-1',
      agentId: 'worker:1',
      responseId: '..',
      callId: '../peer',
    );
    expect(
      layout.toolOutput(origin),
      '/home/j/.bestie/conversations/c-1/agents/worker%3A1/'
      '%2E%2E/tools/%2E%2E%2Fpeer/output',
    );
  });

  test('knows what lies under the conversations', () {
    expect(
      layout.contains(
        '/home/j/.bestie/conversations/c-1/agents/sub-1/r/tools/call-9/output',
      ),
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
        const ToolCallIdentity(
          conversationId: 'c-1',
          agentId: 'primary',
          responseId: 'r',
          callId: 'call-1',
        ),
      ),
      r'C:\Users\j\.bestie\conversations\c-1\agents\primary\r\tools\call-1\output',
    );
    expect(windows.contains(r'C:\Users\j\.bestie\conversations\c-1'), isTrue);
  });
}
