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
  late List<String> opened;
  const weights = [1, 2, 3];
  const model = [4, 5];
  const voice = [6, 7, 8];
  const recognizer = 'asr.gguf';
  final style = p.style == p.Style.windows
      ? FileSystemStyle.windows
      : FileSystemStyle.posix;
  final checkpoint = p.join('tts', 'model.q8.gguf');
  final speaker = p.join('voices', 'tilly.safetensors');

  DownloadFile asset(String path, List<int> contents) => DownloadFile(
    url:
        'https://huggingface.co/owner/repo/resolve/revision/${p.basename(path)}',
    relativePath: path,
    bytes: contents.length,
    sha256: sha256.convert(contents).toString(),
  );

  File write(String directory, String name, List<int> bytes) {
    final file = fs.file(p.join(directory, name));
    file.parent.createSync(recursive: true);
    return file..writeAsBytesSync(bytes);
  }

  File legacy(List<int> bytes) =>
      write(p.join(store.root, 'nemo-0.4.0-v1'), recognizer, bytes);

  void prepare() {
    write(plan.staging, recognizer, weights);
    write(plan.staging, checkpoint, model);
    write(plan.staging, speaker, voice);
  }

  setUp(() {
    opened = [];
    fs = MemoryFileSystem.test(
      style: style,
      opHandle: (path, operation) {
        if (operation == FileSystemOp.open) opened.add(path);
      },
    );
    store = SpeechPackStore(
      assets: null,
      root: fs.path.absolute('speech'),
      fileSystem: fs,
    );
    plan = SpeechPackDefinition(
      root: store.root,
      id: 'speech-v2',
      recognizer: asset(recognizer, weights),
      checkpoint: [asset(checkpoint, model)],
      voices: [asset(speaker, voice)],
      metadata: const {'manifest': 'v2', 'terms': 'terms of use'},
    );
  });

  test('only a complete verified directory becomes ready', () async {
    prepare();
    expect(store.staged(plan), isTrue);
    expect(await store.ready(plan), isFalse);
    expect(await store.verifiedBytes(plan), plan.job.totalBytes);
    await store.publish(plan);
    expect(store.staged(plan), isFalse);
    expect(await store.ready(plan), isTrue);
    expect(fs.file(plan.asr).readAsBytesSync(), weights);
    expect(fs.file(p.join(plan.tts, 'model.q8.gguf')).readAsBytesSync(), model);
    final installed = fs.file(p.join(plan.voices, 'tilly.safetensors'));
    expect(installed.readAsBytesSync(), voice);
    installed.writeAsBytesSync([6, 7, 9]);
    expect(await store.ready(plan), isFalse);
    await store.remove(plan, installed: true);
    expect(store.installed(plan), isFalse);
  });

  SpeechPackStore restart() =>
      SpeechPackStore(assets: null, root: plan.root, fileSystem: fs);

  test('verified downloads survive publication and restarts', () async {
    prepare();
    expect(await store.verifiedBytes(plan), plan.job.totalBytes);
    expect(opened, [
      p.join(plan.staging, recognizer),
      p.join(plan.staging, checkpoint),
      p.join(plan.staging, speaker),
    ]);

    opened.clear();
    expect(await restart().verifiedBytes(plan), plan.job.totalBytes);
    await restart().publish(plan);
    expect(await restart().ready(plan), isTrue);
    expect(await restart().ready(plan), isTrue);
    expect(opened, isEmpty);

    await store.remove(plan, installed: false);
    expect(await restart().ready(plan), isTrue);
    expect(opened, isEmpty);
    await store.remove(plan, installed: true);
    expect(fs.directory(plan.job.checksums).listSync(), isEmpty);
  });

  test('existing installs without receipts are checked only once', () async {
    prepare();
    await store.publish(plan);
    fs.directory(plan.job.checksums).deleteSync(recursive: true);
    opened.clear();
    expect(restart().hasFiles(plan), isTrue);
    expect(opened, isEmpty);
    expect(await restart().ready(plan), isTrue);
    expect(await restart().ready(plan), isTrue);
    expect(opened, [
      plan.asr,
      p.join(plan.directory, checkpoint),
      p.join(plan.directory, speaker),
    ]);
  });

  test('a changed voice never causes a reread of the other files', () async {
    prepare();
    await store.publish(plan);
    opened.clear();
    final path = p.join(plan.directory, speaker);
    fs.file(path).writeAsBytesSync([0, 0, 0]);
    expect(await restart().ready(plan), isFalse);
    expect(opened, [path]);

    fs.file(path).writeAsBytesSync(voice);
    expect(await restart().ready(plan), isTrue);
    expect(await restart().ready(plan), isTrue);
    expect(opened, [path, path]);
  });

  test(
    'an updated pin applies even if file metadata stayed the same',
    () async {
      prepare();
      await store.publish(plan);
      opened.clear();
      final revised = SpeechPackDefinition(
        root: plan.root,
        id: plan.id,
        recognizer: asset(recognizer, weights),
        checkpoint: [
          asset(checkpoint, [2, 3]),
        ],
        voices: [asset(speaker, voice)],
        metadata: plan.metadata,
      );

      expect(await restart().ready(revised), isFalse);
      expect(opened, [p.join(plan.directory, checkpoint)]);
    },
  );

  test('a cached checksum cannot supply a missing release pin', () async {
    prepare();
    await store.publish(plan);
    final unsigned = SpeechPackDefinition(
      root: plan.root,
      id: plan.id,
      recognizer: DownloadFile(
        url: plan.job.files.first.url,
        relativePath: recognizer,
        bytes: weights.length,
      ),
      checkpoint: [asset(checkpoint, model)],
      voices: [asset(speaker, voice)],
      metadata: plan.metadata,
    );
    expect(await restart().ready(unsigned), isFalse);
  });

  test('missing files and edited notices invalidate a warm pack', () async {
    prepare();
    await store.publish(plan);
    opened.clear();
    final terms = fs.file(p.join(plan.directory, 'notices', 'terms'))
      ..writeAsStringSync('different');
    expect(await restart().ready(plan), isFalse);
    terms.writeAsStringSync('terms of use');
    fs.file(plan.asr).deleteSync();
    expect(restart().hasFiles(plan), isFalse);
    expect(await restart().ready(plan), isFalse);
    expect(opened, isEmpty);
  });

  test('a change in an earlier file aborts a running check', () async {
    final last = p.join(plan.staging, speaker);
    fs = MemoryFileSystem.test(
      style: style,
      opHandle: (path, operation) {
        if (operation == FileSystemOp.open && path == last) {
          write(plan.staging, recognizer, [0, 0, 0]);
        }
      },
    );
    store = restart();
    prepare();
    await expectLater(store.publish(plan), throwsFormatException);
    expect(store.installed(plan), isFalse);
    expect(await store.verifiedBytes(plan), model.length + voice.length);
  });

  test(
    'repair cannot publish staging changed during the final check',
    () async {
      fs = MemoryFileSystem.test(
        style: style,
        opHandle: (path, operation) {
          if (operation == FileSystemOp.open && path == plan.asr) {
            write(plan.staging, recognizer, [0, 0, 0]);
          }
        },
      );
      store = restart();
      prepare();
      await store.publish(plan);
      final broken = [0, 0, 0];
      fs.file(plan.asr).writeAsBytesSync(broken);
      prepare();
      await expectLater(store.publish(plan), throwsFormatException);
      expect(fs.file(plan.asr).readAsBytesSync(), broken);
      expect(store.staged(plan), isTrue);
    },
  );

  test('an explicit upgrade copies the recognizer independently', () async {
    final previous = legacy(weights);
    expect(await store.ready(plan), isFalse);
    expect(await store.verifiedBytes(plan), 0);
    expect(store.staged(plan), isFalse);
    await store.stageRecognizer(plan);
    expect(await store.verifiedBytes(plan), weights.length);
    write(plan.staging, checkpoint, model);
    write(plan.staging, speaker, voice);
    await store.publish(plan);
    expect(await store.ready(plan), isTrue);
    fs.file(plan.asr).writeAsBytesSync([0]);
    expect(previous.readAsBytesSync(), weights);
    await store.remove(plan, installed: true);
    expect(previous.readAsBytesSync(), weights);
  });

  test('a same-length bad legacy file never counts as verified', () async {
    final previous = legacy([3, 2, 1]);
    await store.stageRecognizer(plan);
    write(plan.staging, checkpoint, model);
    write(plan.staging, speaker, voice);
    expect(await store.verifiedBytes(plan), model.length + voice.length);
    await expectLater(store.publish(plan), throwsFormatException);
    expect(previous.readAsBytesSync(), [3, 2, 1]);
    expect(store.installed(plan), isFalse);
  });

  test('a partial or already staged file takes precedence', () async {
    legacy(weights);
    final partial = write(plan.staging, '$recognizer.part', [1]);
    await store.stageRecognizer(plan);
    final target = fs.file(p.join(plan.staging, recognizer));
    expect(target.existsSync(), isFalse);
    expect(partial.readAsBytesSync(), [1]);
    partial.deleteSync();
    target.writeAsBytesSync([0]);
    await store.stageRecognizer(plan);
    expect(target.readAsBytesSync(), [0]);
  });

  test('missing or short recognizers are left for download', () async {
    await store.stageRecognizer(plan);
    expect(store.staged(plan), isFalse);
    legacy([1]);
    await store.stageRecognizer(plan);
    expect(store.staged(plan), isFalse);
  });

  test('upgrade does not follow a symlink in the old pack', () async {
    final file = legacy(weights);
    final path = file.path;
    final moved = file.renameSync('$path.other');
    fs.link(path).createSync(moved.path);
    await store.stageRecognizer(plan);
    expect(store.staged(plan), isFalse);
  });

  test(
    'an unavailable legacy copy leaves the recognizer for download',
    () async {
      fs = MemoryFileSystem.test(
        style: style,
        opHandle: (_, operation) {
          if (operation == FileSystemOp.copy) {
            throw const FileSystemException('old pack unavailable');
          }
        },
      );
      store = SpeechPackStore(assets: null, root: plan.root, fileSystem: fs);
      final previous = legacy(weights);
      await store.stageRecognizer(plan);
      expect(await store.verifiedBytes(plan), 0);
      expect(previous.readAsBytesSync(), weights);
    },
  );

  test(
    'repair reuses recognition and replaces only after verification',
    () async {
      prepare();
      await store.publish(plan);
      final installed = fs.file(p.join(plan.directory, speaker))
        ..writeAsBytesSync([0]);
      await store.stageRecognizer(plan);
      expect(await store.verifiedBytes(plan), weights.length);
      write(plan.staging, checkpoint, model);
      await expectLater(store.publish(plan), throwsFormatException);
      expect(installed.readAsBytesSync(), [0]);
      write(plan.staging, speaker, voice);
      await store.publish(plan);
      expect(installed.readAsBytesSync(), voice);
      expect(await store.ready(plan), isTrue);
    },
  );

  test('a changed checkpoint prevents publication', () async {
    prepare();
    write(plan.staging, checkpoint, [5, 4]);
    await expectLater(store.publish(plan), throwsFormatException);
    expect(store.installed(plan), isFalse);
    expect(store.staged(plan), isTrue);
  });

  test('the voice directory cannot contain extra files or links', () async {
    prepare();
    final extra = write(plan.staging, p.join('voices', 'extra'), voice);
    await expectLater(store.publish(plan), throwsFormatException);
    expect(store.installed(plan), isFalse);
    extra.deleteSync();
    await store.publish(plan);
    final installed = fs.file(p.join(plan.directory, speaker))..deleteSync();
    final other = write(store.root, 'other', voice);
    fs.link(installed.path).createSync(other.path);
    expect(await store.ready(plan), isFalse);
  });

  test('publication cannot write through a linked notice', () async {
    prepare();
    final other = write(store.root, 'other', voice);
    final path = p.join(plan.staging, 'notices', 'terms');
    fs.link(path).createSync(other.path, recursive: true);
    await expectLater(store.publish(plan), throwsFormatException);
    expect(other.readAsBytesSync(), voice);
    expect(store.installed(plan), isFalse);
  });

  test('a missing or edited release manifest is rejected', () {
    expect(store.read, throwsFormatException);
    final assets = fs.directory(p.join(store.root, 'assets'))
      ..createSync(recursive: true);
    assets.childFile('manifest.json').writeAsStringSync('{}');
    final broken = SpeechPackStore(
      assets: assets.path,
      root: store.root,
      fileSystem: fs,
    );
    expect(broken.read, throwsFormatException);
  });
}
