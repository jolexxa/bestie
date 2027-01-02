import 'package:agentic_terminal/agentic_terminal.dart';

import '../support/harness.dart';
import '../support/scripted_endpoint.dart';

void main() {
  fuzzTest(
    'composer keeps edits through terminal resizes',
    (app, random, steps) async {
      var text = 'p';
      app.paste(text);
      await app.composer(text);
      for (var i = 0; i < steps; i++) {
        final size = random.nextBool() ? 76 : 146;
        app.resize(size, 25 + random.nextInt(12));
        if (text.length >= 16 || text.length > 1 && random.nextBool()) {
          app.key(TerminalKey.backspace);
          text = text.substring(0, text.length - 1);
        } else {
          final next = random.nextInt(100).toString().padLeft(2, '0');
          app.paste(next);
          text += next;
        }
        await app.composer(text);
      }
    },
    provider: ScriptedEndpoint(),
    flow: 'chat',
  );
}
