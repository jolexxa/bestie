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

Duration stream(String? language, {required bool autoDetect}) {
  final chunks = <String>[];
  for (var end = 24; end <= dartSource.length; end += 24) {
    chunks.add(dartSource.substring(0, end));
  }
  chunks.add(dartSource);
  final watch = Stopwatch()..start();
  for (final partial in chunks) {
    highlightSpan(code: partial, language: language, autoDetect: autoDetect);
  }
  watch.stop();
  return watch.elapsed;
}

void main() {
  highlightSpan(code: 'warm up', language: 'dart');
  final cases = <String, Duration>{
    'untagged fence, autoDetect on (settled)': stream(null, autoDetect: true),
    'untagged fence, autoDetect off (streaming)': stream(
      null,
      autoDetect: false,
    ),
    'tagged ```dart': stream('dart', autoDetect: true),
  };
  final updates = (dartSource.length / 24).ceil() + 1;
  for (final MapEntry(key: name, value: elapsed) in cases.entries) {
    final perUpdate = elapsed.inMicroseconds / updates / 1000;
    stdout.writeln(
      '${name.padRight(40)} ${elapsed.inMilliseconds.toString().padLeft(6)} ms'
      ' total  ${perUpdate.toStringAsFixed(2).padLeft(8)} ms/update',
    );
  }
  final again = Stopwatch()..start();
  highlightSpan(code: dartSource);
  again.stop();
  stdout.writeln(
    'cached full block, autoDetect on        ${again.elapsedMicroseconds} us',
  );
}
