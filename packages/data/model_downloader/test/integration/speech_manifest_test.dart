@Tags(['integration'])
library;

import 'dart:io';
import 'dart:isolate';

import 'package:model_downloader/model_downloader.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  test(
    'release manifest pins three models and exactly ten tokenizer files',
    () async {
      final package = await Isolate.resolvePackageUri(
        Uri.parse('package:model_downloader/model_downloader.dart'),
      );
      final assets = package!
          .resolve('../../../../assets/speech/')
          .toFilePath();
      final temp = await Directory.systemTemp.createTemp('bestie-pins-');
      addTearDown(() => temp.delete(recursive: true));
      final store = SpeechPackStore(
        assets: assets,
        root: p.join(temp.path, 'speech'),
      );
      final plan = store.read();
      expect(store.volumePath, temp.path);
      expect(plan.notices, contains('Licensed by NVIDIA Corporation'));
      expect(plan.weights, hasLength(3));
      expect(plan.ranges, hasLength(2));
      expect(plan.members.map((m) => m.name).toSet(), hasLength(10));
      expect(plan.job.totalBytes, 1378436256);
      expect(plan.installedBytes, 1367957471);
      expect(
        plan.destinations,
        containsAll([
          plan.directory,
          plan.staging,
          plan.path('asr'),
          plan.path('tts'),
          plan.path('codec'),
          for (final member in plan.members)
            p.join(plan.path('tokenizer'), member.name),
        ]),
      );
      for (final file in plan.job.files) {
        expect(file.url, matches(RegExp('/resolve/[a-f0-9]{40}/')));
        expect(file.sha256, matches(RegExp(r'^[a-f0-9]{64}$')));
      }
      await Directory(plan.staging).create(recursive: true);
      expect(await store.verifiedBytes(plan), 0);
      await expectLater(
        store.publish(plan),
        throwsA(isA<FileSystemException>()),
      );
      expect(await store.ready(plan), isFalse);
      expect(Directory(plan.directory).existsSync(), isFalse);
      await Directory(plan.path('tokenizer')).create(recursive: true);
      final notices = Directory(p.join(plan.directory, 'notices'));
      await notices.create();
      for (final name in plan.metadata.keys) {
        await File(p.join(notices.path, name)).writeAsString('changed');
      }
      for (final weight in plan.weights) {
        await File(p.join(plan.directory, weight.relativePath)).create();
      }
      for (final member in plan.members) {
        await File(p.join(plan.path('tokenizer'), member.name)).create();
      }
      expect(await store.ready(plan), isFalse);
    },
  );
}
