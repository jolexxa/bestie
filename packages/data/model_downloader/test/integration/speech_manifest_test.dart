@Tags(['integration'])
library;

import 'dart:io';
import 'dart:isolate';

import 'package:model_downloader/model_downloader.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory temp;
  late SpeechPackStore store;
  late SpeechPackDefinition plan;

  setUp(() async {
    final package = await Isolate.resolvePackageUri(
      Uri.parse('package:model_downloader/model_downloader.dart'),
    );
    final assets = package!.resolve('../../../../assets/speech/').toFilePath();
    temp = await Directory.systemTemp.createTemp('bestie-pins-');
    addTearDown(() => temp.delete(recursive: true));
    store = SpeechPackStore(
      assets: assets,
      root: p.join(temp.path, 'speech'),
    );
    plan = store.read();
  });

  test('release pins Nemotron, Phonon and 42 English voices', () {
    expect(store.volumePath, temp.path);
    expect(plan.notices, contains('Licensed by NVIDIA Corporation'));
    expect(plan.notices, contains('Gradium Phonon 31M English'));
    expect(plan.notices, contains('Apache License, Version 2.0'));
    expect(plan.job.files, hasLength(46));
    expect(plan.job.totalBytes, 775425625);
    expect(plan.directory, p.join(store.root, 'speech-v2'));
    expect(plan.asr, endsWith('nemotron-speech-streaming-en-0.6b.q8_0.gguf'));
    expect(plan.tts, p.join(plan.directory, 'tts'));
    expect(plan.voices, p.join(plan.directory, 'voices'));

    final files = plan.job.files.map((file) => file.relativePath).toSet();
    expect(files, hasLength(46));
    expect(files, contains(p.basename(plan.asr)));
    expect(
      files.where((file) => p.dirname(file) == 'tts').map(p.basename),
      unorderedEquals(['model.q8.gguf', 'config.json', 'tokenizer.json']),
    );
    final voices = files.where((path) => p.dirname(path) == 'voices');
    expect(voices, hasLength(42));
    expect(
      voices.map(p.basename),
      everyElement(matches(RegExp(r'^[a-zA-Z0-9_-]{16}\.safetensors$'))),
    );
    expect(voices, contains(p.join('voices', '4rdlkbxRv4m3UQTW.safetensors')));
    expect(plan.directories, unorderedEquals([plan.staging, plan.directory]));
    expect(
      plan.contents,
      containsAll([
        plan.tts,
        plan.voices,
        for (final file in files) ...[
          p.join(plan.staging, file),
          p.join(plan.directory, file),
        ],
      ]),
    );
    for (final file in plan.job.files) {
      expect(plan.job.escapes(file), isFalse);
      expect(
        file.url,
        matches(
          RegExp(r'^https://huggingface\.co/[^/]+/[^/]+/resolve/[a-f0-9]{40}/'),
        ),
      );
      expect(file.sha256, matches(RegExp(r'^[a-f0-9]{64}$')));
      final headers = <String, String>{};
      plan.job.access!.authorize(Uri.parse(file.url), headers);
      expect(headers, isEmpty);
    }
  });

  test('incomplete or modified installations never become ready', () async {
    await Directory(plan.staging).create(recursive: true);
    expect(await store.verifiedBytes(plan), 0);
    await expectLater(store.publish(plan), throwsFormatException);
    expect(await store.ready(plan), isFalse);
    expect(Directory(plan.directory).existsSync(), isFalse);
    for (final name in plan.metadata.keys) {
      await File(
        p.join(plan.directory, 'notices', name),
      ).create(recursive: true).then((file) => file.writeAsString('changed'));
    }
    for (final file in plan.job.files) {
      await File(
        p.join(plan.directory, file.relativePath),
      ).create(recursive: true);
    }
    expect(await store.ready(plan), isFalse);
  });
}
