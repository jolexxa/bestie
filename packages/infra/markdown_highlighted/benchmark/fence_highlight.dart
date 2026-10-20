// Times highlightSpan the way a streaming reply exercises it: the last
// fenced block grows by one chunk per update, so every call misses the LRU.
//
//   dart run benchmark/fence_highlight.dart
import 'dart:io';

import 'package:markdown_highlighted/markdown_highlighted.dart';

const dartSource = r'''
import 'dart:async';

final class Counter {
  Counter({required this.step});
  final int step;
  int _value = 0;

  Stream<int> ticks(Duration every) async* {
    while (true) {
      await Future<void>.delayed(every);
      _value += step;
      yield _value;
    }
  }
}

Future<void> main() async {
  final counter = Counter(step: 2);
  await for (final tick in counter.ticks(const Duration(milliseconds: 10))) {
    print('tick $tick');
    if (tick > 40) break;
  }
}
''';

Duration stream(String? language, {required bool streaming}) {
  final chunks = <String>[];
  for (var end = 24; end <= dartSource.length; end += 24) {
    chunks.add(dartSource.substring(0, end));
  }
  chunks.add(dartSource);
  final watch = Stopwatch()..start();
  for (final partial in chunks) {
    highlightSpan(code: partial, language: language, streaming: streaming);
  }
  watch.stop();
  return watch.elapsed;
}

void main() {
  highlightSpan(code: 'warm up', language: 'dart');
  highlightSpan(code: 'warm up\n');
  final cases = <String, Duration>{
    'untagged fence, streaming': stream(null, streaming: true),
    'untagged fence, settled': stream(null, streaming: false),
    'tagged ```dart': stream('dart', streaming: true),
  };
  final updates = (dartSource.length / 24).ceil() + 1;
  for (final MapEntry(key: name, value: elapsed) in cases.entries) {
    final perUpdate = (elapsed.inMicroseconds / updates / 1000).toStringAsFixed(
      2,
    );
    stdout.writeln(
      '${name.padRight(40)} ${elapsed.inMilliseconds.toString().padLeft(5)} ms '
      'total ${perUpdate.padLeft(8)} ms/update',
    );
  }
  final again = Stopwatch()..start();
  highlightSpan(code: dartSource);
  again.stop();
  stdout.writeln(
    'cached full block, settled               ${again.elapsedMicroseconds} us',
  );
}
