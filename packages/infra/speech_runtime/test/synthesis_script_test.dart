import 'package:speech_runtime/src/synthesis_script.dart';
import 'package:test/test.dart';

void main() {
  test(
    'keeps sentences intact, including abbreviations and closing quotes',
    () {
      expect(
        synthesisScript(
          ' Dr. J. Palmer asked, “Is version 2.4.1 ready?”\n'
          'Yes!   It runs on e.g. Linux. Next… Last word',
        ),
        [
          'Dr. J. Palmer asked, “Is version 2.4.1 ready?”',
          'Yes!',
          'It runs on e.g. Linux.',
          'Next…',
          'Last word',
        ],
      );
    },
  );

  test('preserves short clauses and chooses a break in a long sentence', () {
    const beginning =
        'Yes, I checked the change and it passed all the local tests,';
    const ending =
        'including the ones on Windows and the slow ones on the other machine.';
    expect(synthesisScript('$beginning $ending'), [beginning, ending]);
  });

  test('keeps a short sentence with several version numbers together', () {
    const versions =
        'This includes version three, ten, two for Windows and '
        'version three, one, two for Linux.';
    expect(synthesisScript(versions), [versions]);
  });

  test('preserves every word in order across bounded requests', () {
    final words = List.generate(250, (i) => 'word$i');
    final script = synthesisScript(words.join(' '));
    expect(script, hasLength(11));
    expect(script.first.split(' '), hasLength(24));
    expect(script.join(' '), words.join(' '));
  });

  test('does not generate requests for whitespace', () {
    expect(synthesisScript('  \t  \n '), isEmpty);
  });
}
