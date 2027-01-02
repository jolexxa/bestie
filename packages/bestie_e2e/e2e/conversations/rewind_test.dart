import 'package:agentic_terminal/agentic_terminal.dart';
import 'package:test/test.dart';

import '../support/harness.dart';
import '../support/scripted_endpoint.dart';

void main() {
  bestieTest(
    'retry a message, then edit it without carrying over discarded replies',
    (app, endpoint) async {
      const prompt = 'Name a color';
      await app.submit(prompt);
      await app.see('reply-1');

      await app.rewindLatest(prompt);
      app.key(TerminalKey.enter);
      await app.see('reply-2');

      await app.rewindLatest(prompt);
      app.paste(' please');
      await app.composer('$prompt please');
      app.key(TerminalKey.enter);
      await app.see('reply-3');

      expect(endpoint.prompts, hasLength(3));
      expect(endpoint.prompts[1], contains(prompt));
      expect(endpoint.prompts.last, contains('$prompt please'));
      expect(
        endpoint.prompts.skip(1),
        everyElement(isNot(contains('reply-'))),
      );
    },
    provider: ScriptedEndpoint(),
    tags: ['conversations', 'rewind'],
  );
}
