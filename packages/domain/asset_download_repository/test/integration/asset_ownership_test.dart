@Tags(['integration'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:asset_download_repository/asset_download_repository.dart';
import 'package:local_models_repository/local_models_repository.dart';
import 'package:model_index_store/model_index_store.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'asset_owner.dart' hide main;

void main() {
  late Directory root;
  late Probe observer;
  Process? owner;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('bestie-ownership-');
    observer = Probe(root.path);
  });
  Future<int?> stop() async {
    final process = owner;
    if (process == null) return null;
    owner = null;
    // On Windows the launcher and the process holding the locks can differ.
    await process.stdin.close();
    return process.exitCode;
  }

  tearDown(() async {
    await stop();
    await observer.downloads.dispose();
    await root.delete(recursive: true);
  });

  Future<void> start(String mode) async {
    final package = await Isolate.resolvePackageUri(
      Uri.parse(
        'package:asset_download_repository/asset_download_repository.dart',
      ),
    );
    final config = await Isolate.packageConfig;
    final process = await Process.start(Platform.resolvedExecutable, [
      if (config != null) '--packages=${config.toFilePath()}',
      package!.resolve('../test/integration/asset_owner.dart').toFilePath(),
      root.path,
      mode,
    ]);
    owner = process;
    final errors = process.stderr.transform(utf8.decoder).join();
    final ready = await process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .take(1)
        .toList();
    if (ready.isEmpty) fail(await errors);
    expect(ready.single, switch (mode) {
      'reader' => 'reading',
      'bundle' => 'owned 2',
      _ => 'owned 1',
    });
    await observer.downloads.restore();
  }

  test(
    'one transfer per bundle component across windows and revisions',
    () async {
      await start('bundle');
      final downloads = observer.downloads;
      final model = quant('model');
      expect(await downloads.download(model), isA<DownloadOwnedElsewhere>());
      expect(
        await downloads.download(projector),
        isA<DownloadOwnedElsewhere>(),
      );
      expect(
        await downloads.download(quant('model', revision: 'second')),
        isA<DownloadOwnedElsewhere>(),
      );
      expect(
        (await downloads.downloadBundle(quant('unrelated'), projector)).model,
        isA<DownloadOwnedElsewhere>(),
      );
      expect(
        await downloads.discardDownload(model.downloadId),
        isA<DiscardFailed>(),
      );
      final partial = File(
        p.join(root.path, 'models', 'org', 'model', 'model.gguf.part'),
      );
      expect(partial.readAsStringSync(), 'partial');
      expect(observer.runs, isEmpty);
      final other = quant('other');
      expect(await downloads.download(other), isA<DownloadAccepted>());
      await pumpEventQueue();
      expect(observer.runs, hasLength(1));
      expect(await stop(), interruptedExitCode);
      await downloads.restore();
      expect(observer.runs, hasLength(1));
      final read = await observer.ledger.read() as StoreLoaded<DownloadLedger>;
      expect(
        read.value.downloads.map((r) => r.id),
        unorderedEquals([
          model.downloadId,
          projector.downloadId,
          other.downloadId,
        ]),
      );
      expect(await downloads.resume(model.downloadId), isA<ResumeQueued>());
      await pumpEventQueue();
      expect(observer.runs, hasLength(2));
    },
  );

  test('two windows can read until the last reader exits', () async {
    await start('reader');
    observer.installed = true;
    final downloads = observer.downloads;
    final lease = await downloads.acquireSpeechPack() as SpeechPackInUse;
    await lease.release();
    expect((await downloads.removeSpeechPack()).status, SpeechPackStatus.busy);
    expect(observer.installed, isTrue);
    expect(await stop(), 0);
    expect(
      (await downloads.refreshSpeechPack()).status,
      SpeechPackStatus.ready,
    );
    expect(
      (await downloads.removeSpeechPack()).status,
      SpeechPackStatus.absent,
    );
    expect(observer.installed, isFalse);
    expect(observer.runs, isEmpty);
  });

  test('a crash during speech installation leaves a resumable pack', () async {
    await start('speech');
    final downloads = observer.downloads;
    expect((await downloads.refreshSpeechPack()).status, SpeechPackStatus.busy);
    expect((await downloads.removeSpeechPack()).status, SpeechPackStatus.busy);
    expect(
      (await downloads.downloadSpeechPack()).status,
      SpeechPackStatus.busy,
    );
    expect(await stop(), interruptedExitCode);
    final status = await downloads.refreshSpeechPack();
    expect(status.status, SpeechPackStatus.paused);
    expect(observer.runs, isEmpty);
    expect(
      (await downloads.downloadSpeechPack()).status,
      SpeechPackStatus.active,
    );
    await observer.started.future;
    expect(observer.runs, hasLength(1));
  });
}
