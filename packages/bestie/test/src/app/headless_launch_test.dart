import 'package:bestie/src/app/headless_launch.dart';
import 'package:test/test.dart';

void main() {
  test('outside commands need an explicit flag', () {
    const flag = '--allow-unsandboxed-requests';
    expect(
      (HeadlessLaunch.parse([]) as LaunchAgent).allowUnsandboxedRequests,
      isFalse,
    );
    expect(HeadlessLaunch.parse([flag, flag]), isA<InvalidLaunch>());
    for (final args in [
      [flag],
      [flag, '--model=local:x'],
      ['--model', 'local:x', flag],
    ]) {
      expect(
        (HeadlessLaunch.parse(args) as LaunchAgent).allowUnsandboxedRequests,
        isTrue,
      );
    }
  });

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
