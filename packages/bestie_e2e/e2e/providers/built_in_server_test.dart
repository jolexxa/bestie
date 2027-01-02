import '../support/built_in_server.dart';
import '../support/harness.dart';

void main() {
  fuzzTest(
    'GPT-OSS responds while the terminal layout changes',
    (app, random, steps) async {
      final number = 100 + random.nextInt(300);
      final prompt = 'What is $number + 500? Reply in digits only.';
      await app.submit(prompt);
      await app.see('Message bestie');
      for (var i = 0; i < steps; i++) {
        app.resize(72 + random.nextInt(90), 25 + random.nextInt(20));
        await Future<void>.delayed(
          Duration(milliseconds: 10 + random.nextInt(70)),
        );
      }
      app.resize(112, 34);
      await app.see('${number + 500}', timeout: const Duration(seconds: 60));
    },
    provider: BuiltInServer(),
    flow: 'providers',
  );
}
