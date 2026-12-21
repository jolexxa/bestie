import 'dart:typed_data';

import 'package:engine_protocol/engine_protocol.dart';
import 'package:test/test.dart';

void main() {
  test('encoding failures preserve their cause', () {
    const failure = EncodingFailed('bad');
    expect(failure.message, 'bad');
    expect(const EncodingSucceeded(), isA<EncodingResult>());
  });
  PreparedPrompt prompt({String digest = 'red', int last = 2, int start = 1}) =>
      PreparedPrompt(Int64List.fromList([1, last]), [
        EmbeddingSpan(
          start: start,
          extent: const PromptExtent(tokenCount: 80, positionCount: 4),
          fingerprint: digest,
          encoderId: 'a',
        ),
      ]);

  test('rows, cursor and sampler advance independently across an image', () {
    final value = PromptPrepared(prompt()).prompt;
    expect(value.valid, isTrue);
    expect(value.length, 82);
    expect(value.textOffset(1), 1);
    expect(value.positionAt(1), 1);
    expect(value.minimumCeiling(81), 1);
    expect(value.minimumCeiling(82), 5);
    expect(value.samplerPrefix(82), [1, 2]);
    expect(value.commonPrefix(prompt()), 82);
    expect(value.commonPrefix(prompt(last: 3)), 81);
    expect(value.commonPrefix(prompt(digest: 'blue')), 1);
    expect(value.commonPrefix(PreparedPrompt(value.tokens, const [])), 1);
  });

  test('requires valid offsets and a final text token', () {
    expect(prompt(start: -1).valid, isFalse);
    expect(prompt(start: 2).valid, isFalse);
    expect(const PromptPreparationFailed('missing').message, 'missing');
  });
}
