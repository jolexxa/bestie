import 'package:bestie/src/app/headless_launch.dart';
import 'package:test/test.dart';

void main() {
  test('only omission falls back to settings', () {
    expect((HeadlessLaunch.parse([]) as LaunchAgent).model, isNull);
    for (final args in [
      ['--model'],
      ['--model', 'qwen'],
      ['--model', 'local:'],
      ['--other'],
      ['--model', 'local:a', '--model', 'local:b'],
    ]) {
      expect(HeadlessLaunch.parse(args), isA<InvalidLaunch>());
    }
  });

  test('keeps the qualified selection intact', () {
    expect(
      (HeadlessLaunch.parse(['--model', 'local:qwen']) as LaunchAgent).model,
      'local:qwen',
    );
    expect(
      (HeadlessLaunch.parse(['--model=custom:org/model:tag']) as LaunchAgent)
          .model,
      'custom:org/model:tag',
    );
  });
}
