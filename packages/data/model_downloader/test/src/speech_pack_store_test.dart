import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:file/file.dart';
import 'package:file/memory.dart';
import 'package:model_downloader/model_downloader.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late FileSystem fs;
  late SpeechPackStore store;
  late SpeechPackDefinition plan;
  late Uint8List range;
  const weights = [1, 2, 3];
  const dictionary = [4, 5, 6];
  String digest(List<int> bytes) => sha256.convert(bytes).toString();
  void prepare({String? memberName, int type = 48}) {
    range = Uint8List(515)
      ..setAll(0, utf8.encode('./${memberName ?? 'dictionary'}'))
      ..[156] = type
      ..setAll(512, dictionary);
    plan = SpeechPackDefinition(
      root: store.root,
      id: 'v2',
      job: DownloadJob(
        directory: p.join(store.root, '.v2.staging'),
        files: [
          DownloadFile(
            url: 'https://hub.test/weights',
            relativePath: 'weights.gguf',
            bytes: weights.length,
            sha256: digest(weights),
          ),
          DownloadFile(
            url: 'https://hub.test/archive',
            relativePath: 'archive.tar',
            bytes: range.length,
            sha256: digest(range),
            slice: const DownloadSlice(offset: 100, sourceBytes: 1000),
          ),
        ],
      ),
      paths: const {'asr': 'weights.gguf', 'tokenizer': 'tokenizer'},
      members: [
        SpeechMember(
          name: 'dictionary',
          bytes: 3,
          digest: digest(dictionary),
          range: 0,
          offset: 512,
        ),
      ],
      rangeDigest: digest(range),
      metadata: const {'manifest': 'v2', 'terms': 'NVIDIA'},
    );
    final folder = fs.directory(plan.staging)..createSync(recursive: true);
    folder.childFile('weights.gguf').writeAsBytesSync(weights);
    folder.childFile('archive.tar').writeAsBytesSync(range);
  }

  setUp(() {
    fs = MemoryFileSystem.test(
      style: p.style == p.Style.windows
          ? FileSystemStyle.windows
          : FileSystemStyle.posix,
    );
    store = SpeechPackStore(
      assets: null,
      root: fs.path.absolute('speech'),
      fileSystem: fs,
    );
    prepare();
  });
  test('only a complete verified directory becomes ready', () async {
    expect(store.staged(plan), isTrue);
    expect(await store.ready(plan), isFalse);
    expect(await store.verifiedBytes(plan), plan.job.totalBytes);
    await store.publish(plan);
    expect(store.staged(plan), isFalse);
    expect(await store.ready(plan), isTrue);
    final installed = fs.directory(plan.directory);
    expect(installed.childFile('archive.tar').existsSync(), isFalse);
    final dict = installed.childDirectory('tokenizer').childFile('dictionary');
    expect(dict.readAsBytesSync(), dictionary);
    dict.writeAsBytesSync([4, 5, 7]);
    expect(await store.ready(plan), isFalse);
    await store.remove(plan, installed: true);
    expect(store.installed(plan), isFalse);
  });

  test('repair replaces damaged assets only after staging is valid', () async {
    await store.publish(plan);
    final installed = fs.file(plan.path('asr'))..writeAsBytesSync([4, 5, 6]);
    prepare();
    await store.publish(plan);
    expect(installed.readAsBytesSync(), weights);
    expect(await store.ready(plan), isTrue);
  });

  test('damaged weights or range bytes never publish', () async {
    final prior = fs.directory(p.join(store.root, 'v1'))..createSync();
    final stage = fs.directory(plan.staging);
    stage.childFile('weights.gguf').writeAsBytesSync([3, 2, 1]);
    expect(await store.verifiedBytes(plan), range.length);
    await expectLater(store.publish(plan), throwsFormatException);
    stage.childFile('weights.gguf').writeAsBytesSync(weights);
    stage.childFile('archive.tar').writeAsBytesSync([0]);
    await expectLater(store.publish(plan), throwsFormatException);
    expect(prior.existsSync(), isTrue);
    expect(store.installed(plan), isFalse);
    expect(store.staged(plan), isTrue);
  });

  test('only the pinned regular member is extracted', () async {
    prepare(memberName: '../unsafe');
    await expectLater(store.publish(plan), throwsFormatException);
    prepare(type: 50);
    await expectLater(store.publish(plan), throwsFormatException);
    expect(store.installed(plan), isFalse);
    expect(fs.file(p.join(plan.staging, 'unsafe')).existsSync(), isFalse);
  });

  test('unexpected files do not enter an installed pack', () async {
    fs.directory(plan.staging).childFile('unexpected').createSync();
    await expectLater(store.publish(plan), throwsFormatException);
    expect(store.installed(plan), isFalse);
  });

  test('a missing or edited release manifest is rejected', () {
    expect(store.read, throwsFormatException);
    final assets = fs.directory(p.join(store.root, 'assets'))..createSync();
    assets.childFile('manifest.json').writeAsStringSync('{}');
    final broken = SpeechPackStore(
      assets: assets.path,
      root: store.root,
      fileSystem: fs,
    );
    expect(broken.read, throwsFormatException);
  });
}
