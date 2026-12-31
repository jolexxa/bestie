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

  test('keeps the same voice request through a long list', () {
    const list =
        'I changed how the window receives updates and ran the same test '
        'again with a slow connection, a second copy of the app, and a '
        'full queue of other work in the background.';
    expect(synthesisScript('$list The download finished once.'), [
      list,
      'The download finished once.',
    ]);
  });

  test('chooses a clause boundary for an unusually long sentence', () {
    const beginning =
        'Yes, I checked the change and it passed all the local tests '
        'on the first machine as well as the second,';
    const ending =
        'including the ones on Windows and the slow ones we usually '
        'save for the end of the day when the office is empty.';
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
    expect(script, hasLength(7));
    expect(script.first.split(' '), hasLength(40));
    expect(script.join(' '), words.join(' '));
  });

  test('does not generate requests for whitespace', () {
    expect(synthesisScript('  \t  \n '), isEmpty);
  });
}
