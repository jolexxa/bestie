import 'dart:async';

import 'package:asset_download_repository/asset_download_repository.dart';
import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart';
import 'package:file/memory.dart';
import 'package:mocktail/mocktail.dart';
import 'package:model_downloader/model_downloader.dart';
import 'package:model_index_store/model_index_store.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'support/download_fixtures.dart';

class _Downloader extends Mock implements ModelDownloader {}

class _Store extends Mock implements SpeechPackStore {}

class _Ledger extends Mock implements DownloadLedgerStore {}

class _DiskSpace extends Mock implements DiskSpaceDataSource {}

void main() {
  final root = p.style == p.Style.windows ? r'C:\speech' : '/speech';
  final plan = SpeechPackDefinition(
    root: root,
    id: 'voice',
    recognizer: const DownloadFile(
      url: 'https://hf.test/asr',
      relativePath: 'asr.gguf',
      bytes: 20,
      sha256: 'hash',
    ),
    checkpoint: [
      DownloadFile(
        url: 'https://hf.test/tts',
        relativePath: p.join('tts', 'model.q8.gguf'),
        bytes: 75,
        sha256: 'second',
      ),
    ],
    voices: [
      DownloadFile(
        url: 'https://hf.test/voices/tilly.safetensors',
        relativePath: p.join('voices', 'tilly.safetensors'),
        bytes: 5,
        sha256: 'third',
      ),
    ],
    metadata: const {'manifest': 'v2', 'notice': 'license'},
  );
  late _Downloader downloader;
  late _Store store;
  late _Ledger ledger;
  late _DiskSpace space;
  late MemoryFileSystem fs;
  late AssetDownloadRepository downloads;
  late List<ScriptedRun> runs;
  late DownloadLedger disk;
  var claimed = false;
  var ready = false;
  setUpAll(() {
    registerFallbackValue(DownloadLedger.empty);
    registerFallbackValue(plan.job);
  });
  setUp(() {
    claimed = false;
    ready = false;
    disk = DownloadLedger.empty;
    runs = [];
    downloader = _Downloader();
    store = _Store();
    ledger = _Ledger();
    space = _DiskSpace();
    when(store.read).thenReturn(plan);
    when(() => store.stageRecognizer(plan)).thenAnswer((_) async {
      expect(claimed, isTrue);
      expect(disk.downloads.single.status, DownloadRecordStatus.pending);
    });
    when(() => store.hasFiles(plan)).thenAnswer((_) => ready);
    when(() => store.installed(plan)).thenAnswer((_) => ready);
    when(() => store.staged(plan)).thenReturn(false);
    when(() => store.ready(plan)).thenAnswer((_) async => ready);
    when(() => store.verifiedBytes(plan)).thenAnswer((_) async => 0);
    when(() => store.volumePath).thenReturn('/');
    when(() => space.availableBytes('/')).thenReturn(10000000);
    when(() => ledger.claim(any())).thenAnswer((_) async {
      expect(claimed, isFalse);
      claimed = true;
      return AssetClaimed(() async {
        claimed = false;
      });
    });
    when(ledger.lock).thenAnswer((_) async => const LedgerLockAcquired());
    when(ledger.unlock).thenAnswer((_) async {});
    when(ledger.read).thenAnswer((_) async => StoreLoaded(disk));
    when(() => ledger.write(any())).thenAnswer((call) async {
      expect(claimed, isTrue);
      disk = call.positionalArguments.single as DownloadLedger;
      return const StoreWritten();
    });
    when(() => downloader.start(any())).thenAnswer((_) {
      expect(claimed, isTrue);
      expect(disk.downloads.single.status, DownloadRecordStatus.pending);
      final run = ScriptedRun();
      runs.add(run);
      return run.run;
    });
    fs = MemoryFileSystem.test(
      style: p.style == p.Style.windows
          ? FileSystemStyle.windows
          : FileSystemStyle.posix,
    );
    downloads = AssetDownloadRepository(
      hashes: MockHashes(),
      modelsDir: p.join(p.dirname(root), 'models'),
      speechDir: root,
      speechAssetsDir: null,
      downloader: downloader,
      ledgerStore: ledger,
      diskSpace: space,
      speechStore: store,
      fileSystem: fs,
    );
  });
  tearDown(() async {
    await pumpEventQueue();
    for (final run in runs.where((r) => !r.result.isCompleted)) {
      run.cancelsWhenAsked();
    }
    await downloads.dispose();
    expect(claimed, isFalse);
  });

  Future<void> request() async {
    expect(
      (await downloads.downloadSpeechPack()).status,
      SpeechPackStatus.active,
    );
    await pumpEventQueue();
  }

  test(
    'checking setup and dismissing it has no transfer side effects',
    () async {
      final state = await downloads.refreshSpeechPack();
      expect(state.status, SpeechPackStatus.absent);
      expect(state.notices, 'license');
      expect(state.totalBytes, 100);
      verifyNever(() => store.stageRecognizer(plan));
      expect(runs, isEmpty);
      verifyNever(() => ledger.write(any()));
    },
  );

  test('offline readiness survives metadata lock failures', () async {
    ready = true;
    when(ledger.lock).thenAnswer((_) async => const LedgerLockFailed('denied'));
    final state = await downloads.refreshSpeechPack();
    expect(state.status, SpeechPackStatus.ready);
    expect(runs, isEmpty);
    verifyNever(ledger.lock);
  });

  test('owns whole directories and every source and digest', () async {
    await downloads.refreshSpeechPack();
    final keys =
        verify(() => ledger.claim(captureAny())).captured.single as Set<String>;
    expect(
      keys,
      containsAll([
        'target:${plan.directory.toLowerCase()}',
        'target:${plan.staging.toLowerCase()}',
        'source:hf.test/asr',
        'source:hf.test/tts',
        'source:hf.test/voices/tilly.safetensors',
        'digest:hash',
        'digest:second',
        'digest:third',
      ]),
    );
    expect(keys.where((key) => key.startsWith('target:')), hasLength(8));
  });

  test('rejects a linked voice download before taking any locks', () async {
    final staged = p.join(plan.staging, 'voices', 'tilly.safetensors.part');
    fs.link(staged).createSync(p.join(root, 'outside'), recursive: true);
    final result = await downloads.downloadSpeechPack();
    expect(result.status, SpeechPackStatus.failed);
    expect(result.reason, contains('link'));
    verifyNever(() => ledger.claim(any()));
    verifyNever(() => store.stageRecognizer(plan));
    expect(runs, isEmpty);
  });

  test('a read lease excludes removal from verification through use', () async {
    ready = true;
    await downloads.refreshSpeechPack();
    final checked = Completer<bool>();
    final releasing = Completer<void>();
    var releases = 0;
    final key = 'target:${plan.directory.toLowerCase()}';
    when(() => ledger.share(key)).thenAnswer((_) async {
      claimed = true;
      return AssetClaimed(() async {
        releases++;
        await releasing.future;
        claimed = false;
      });
    });
    when(() => store.ready(plan)).thenAnswer((_) {
      expect(claimed, isTrue);
      return checked.future;
    });
    when(() => ledger.claim(any(that: contains(key)))).thenAnswer((_) async {
      expect(claimed, isTrue);
      return const AssetBusy();
    });
    final opening = downloads.acquireSpeechPack();
    await pumpEventQueue();
    expect(claimed, isTrue);
    expect((await downloads.removeSpeechPack()).status, SpeechPackStatus.busy);
    checked.complete(true);
    final lease = await opening as SpeechPackInUse;
    expect(lease.asr, p.join(plan.directory, 'asr.gguf'));
    expect(lease.tts, p.join(plan.directory, 'tts'));
    expect(lease.voices, p.join(plan.directory, 'voices'));
    expect((await downloads.removeSpeechPack()).status, SpeechPackStatus.busy);
    final closing = lease.release();
    expect(lease.release(), same(closing));
    expect(claimed, isTrue);
    releasing.complete();
    await closing;
    await lease.release();
    expect(releases, 1);
    expect(claimed, isFalse);
    verifyNever(() => store.remove(plan, installed: true));
    verifyNever(ledger.lock);
  });

  test('preflight leaves hashes and model access to the reader', () async {
    expect(await downloads.hasSpeechPackFiles(), isFalse);
    ready = true;
    expect(await downloads.hasSpeechPackFiles(), isTrue);
    verifyNever(() => store.ready(plan));
    verifyNever(() => ledger.share(any()));
    verifyNever(() => ledger.claim(any()));
    expect(runs, isEmpty);
    when(store.read).thenThrow(const FormatException('damaged'));
    expect(await downloads.hasSpeechPackFiles(), isFalse);
    expect(await downloads.acquireSpeechPack(), isA<SpeechPackRefused>());
  });

  test('a failed check directs subsequent attempts to setup', () async {
    when(() => store.hasFiles(plan)).thenReturn(true);
    when(
      () => ledger.share(any()),
    ).thenAnswer((_) async => AssetClaimed(() async {}));
    expect(await downloads.hasSpeechPackFiles(), isTrue);
    expect(await downloads.acquireSpeechPack(), isA<SpeechPackRefused>());
    expect(await downloads.hasSpeechPackFiles(), isFalse);
    expect(downloads.speechPack.status, SpeechPackStatus.failed);
    ready = true;
    await downloads.refreshSpeechPack();
    expect(await downloads.hasSpeechPackFiles(), isTrue);
  });

  test(
    'a missing or unreadable pack releases its reader immediately',
    () async {
      ready = true;
      await downloads.refreshSpeechPack();
      when(() => ledger.share(any())).thenAnswer((_) async {
        claimed = true;
        return AssetClaimed(() async => claimed = false);
      });
      ready = false;
      expect(await downloads.acquireSpeechPack(), isA<SpeechPackRefused>());
      expect(claimed, isFalse);
      when(() => store.ready(plan)).thenThrow(const FormatException('damaged'));
      final failed = await downloads.acquireSpeechPack() as SpeechPackRefused;
      expect(failed.reason, contains('damaged'));
      expect(claimed, isFalse);
    },
  );

  test('read contention and lock failure cannot grant stale access', () async {
    ready = true;
    await downloads.refreshSpeechPack();
    when(() => ledger.share(any())).thenAnswer((_) async => const AssetBusy());
    final busy = await downloads.acquireSpeechPack() as SpeechPackRefused;
    expect(busy.reason, contains('busy'));
    when(() => ledger.share(any())).thenAnswer(
      (_) async => const AssetLockFailed('denied'),
    );
    final failed = await downloads.acquireSpeechPack() as SpeechPackRefused;
    expect(failed.reason, 'denied');
    verify(() => store.ready(plan)).called(1);
  });

  test('requires explicit resume if staging appeared since setup', () async {
    await downloads.refreshSpeechPack();
    when(() => store.staged(plan)).thenReturn(true);
    when(() => store.verifiedBytes(plan)).thenAnswer((_) async => 20);
    final found = await downloads.downloadSpeechPack();
    expect(found.status, SpeechPackStatus.paused);
    expect(found.verifiedBytes, 20);
    expect(runs, isEmpty);
    await request();
    await request();
    expect(runs, hasLength(1));
    runs.single.advance(81);
    await pumpEventQueue();
    expect(downloads.speechPack.transferredBytes, 81);
    runs.single.cancelsWhenAsked();
    final paused = await downloads.pauseSpeechPack();
    expect(paused.status, SpeechPackStatus.paused);
    expect(paused.verifiedBytes, 20);
    expect(disk.downloads.single.status, DownloadRecordStatus.paused);
    await downloads.restore();
    await downloads.refreshSpeechPack();
    expect(runs, hasLength(1));
    verifyNever(() => store.publish(plan));
  });

  test('pause during an upgrade never starts a transfer', () async {
    final copying = Completer<void>();
    when(() => store.stageRecognizer(plan)).thenAnswer((_) => copying.future);
    await request();
    final paused = downloads.pauseSpeechPack();
    await pumpEventQueue();
    expect(claimed, isTrue);
    expect(runs, isEmpty);
    copying.complete();
    expect((await paused).status, SpeechPackStatus.paused);
    expect(claimed, isFalse);
    expect(runs, isEmpty);
    expect(disk.downloads.single.status, DownloadRecordStatus.paused);
    verifyNever(() => store.publish(plan));
    await request();
    expect(runs, hasLength(1));
  });

  test('retains the claim until publication finishes', () async {
    final publication = Completer<void>();
    when(() => store.publish(plan)).thenAnswer((_) => publication.future);
    await request();
    await runs.single.settle(const DownloadCompleted());
    await pumpEventQueue();
    expect(claimed, isTrue);
    expect(downloads.speechPack.status, SpeechPackStatus.active);
    publication.complete();
    final complete = await downloads.speechPacks.firstWhere(
      (s) => s.status == SpeechPackStatus.ready,
    );
    expect(claimed, isFalse);
    expect(complete.verifiedBytes, 100);
    expect(disk.downloads.single.status, DownloadRecordStatus.completed);
  });

  test('failed checksum or missing voice requires retry', () async {
    await request();
    await runs.single.settle(
      DownloadChecksumMismatch(
        file: plan.job.files.first,
        expected: 'hash',
        actual: 'bad',
      ),
    );
    await pumpEventQueue();
    final failed = await downloads.refreshSpeechPack();
    expect(failed.status, SpeechPackStatus.failed);
    expect(failed.reason, contains('Checksum mismatch'));
    expect(runs, hasLength(1));
    when(
      () => store.publish(plan),
    ).thenThrow(const FormatException('missing voice'));
    await request();
    await runs.last.settle(const DownloadCompleted());
    await pumpEventQueue();
    expect(downloads.speechPack.reason, contains('missing voice'));
    expect(downloads.speechPack.status, SpeechPackStatus.failed);
    expect(disk.downloads.single.status, DownloadRecordStatus.failed);
  });

  test('does not transfer or remove when any lock is unavailable', () async {
    when(() => ledger.claim(any())).thenAnswer((_) async => const AssetBusy());
    expect(
      (await downloads.downloadSpeechPack()).status,
      SpeechPackStatus.busy,
    );
    expect((await downloads.removeSpeechPack()).status, SpeechPackStatus.busy);
    when(
      () => ledger.claim(any()),
    ).thenAnswer((_) async => const AssetLockFailed('denied'));
    expect((await downloads.downloadSpeechPack()).reason, contains('denied'));
    expect(runs, isEmpty);
    verifyNever(() => ledger.write(any()));
  });

  test('preflight blocks insufficient space and unwritable ledger', () async {
    when(() => space.availableBytes('/')).thenReturn(30);
    expect((await downloads.downloadSpeechPack()).reason, contains('free'));
    when(() => space.availableBytes('/')).thenReturn(10000000);
    when(
      () => ledger.write(any()),
    ).thenAnswer((_) async => const StoreWriteFailed('denied'));
    expect((await downloads.downloadSpeechPack()).reason, contains('denied'));
    expect(runs, isEmpty);
  });

  test(
    'removal rechecks and preserves a newly completed installation',
    () async {
      when(() => store.staged(plan)).thenReturn(true);
      await downloads.refreshSpeechPack();
      ready = true;
      expect(
        (await downloads.removeSpeechPack()).status,
        SpeechPackStatus.ready,
      );
      when(() => store.remove(plan, installed: true)).thenAnswer((_) async {
        ready = false;
      });
      expect(
        (await downloads.removeSpeechPack()).status,
        SpeechPackStatus.absent,
      );
      verify(() => store.remove(plan, installed: true)).called(1);
      expect(runs, isEmpty);
    },
  );

  test('bad release metadata leaves voice setup retryable', () async {
    when(store.read).thenThrow(const FormatException('bad manifest'));
    expect(
      (await downloads.refreshSpeechPack()).reason,
      contains('bad manifest'),
    );
    expect(runs, isEmpty);
  });

  test('an installed pack stays usable when a removal cannot lock', () async {
    ready = true;
    await downloads.refreshSpeechPack();
    when(
      () => ledger.claim(any()),
    ).thenAnswer((_) async => const AssetLockFailed('denied'));
    final result = await downloads.removeSpeechPack();
    expect(result.status, SpeechPackStatus.ready);
    expect(result.reason, 'denied');
    verifyNever(() => store.remove(plan, installed: true));
  });

  test('an unreadable ledger blocks transfer and partial removal', () async {
    when(ledger.read).thenAnswer((_) async => const StoreUnreadable('denied'));
    expect((await downloads.downloadSpeechPack()).reason, 'denied');
    expect((await downloads.removeSpeechPack()).reason, 'denied');
    verifyNever(() => store.remove(plan, installed: false));
    expect(runs, isEmpty);
  });
  test('a failed removal write remains visible for retry', () async {
    when(() => store.remove(plan, installed: false)).thenAnswer((_) async {});
    when(
      () => ledger.write(any()),
    ).thenAnswer((_) async => const StoreWriteFailed('full'));
    expect((await downloads.removeSpeechPack()).reason, 'full');
    expect(runs, isEmpty);
  });
}
