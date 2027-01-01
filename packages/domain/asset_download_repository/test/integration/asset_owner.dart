import 'dart:async';
import 'dart:io';

import 'package:asset_download_repository/asset_download_repository.dart';
import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart';
import 'package:local_models_repository/local_models_repository.dart';
import 'package:mocktail/mocktail.dart';
import 'package:model_downloader/model_downloader.dart';
import 'package:model_index_store/model_index_store.dart';
import 'package:path/path.dart' as p;

import '../src/support/download_fixtures.dart';

const interruptedExitCode = 23;

class _Transport extends Mock implements ModelDownloader {}

class _Space extends Mock implements DiskSpaceDataSource {}

class _Speech extends Mock implements SpeechPackStore {}

RepoFile _file(String name, String revision) => RepoFile(
  path: '$name.gguf',
  url: Uri.https('huggingface.co', '/org/model/resolve/$revision/$name.gguf'),
  sizeBytes: 100,
);
RepoQuant quant(String name, {String revision = 'first'}) => RepoQuant(
  repo: 'org/model',
  label: name,
  revision: revision,
  files: [_file(name, revision)],
);
final projector = RepoProjector(
  repo: 'org/model',
  revision: 'first',
  file: _file('mmproj', 'first'),
);

class Probe {
  Probe(this.root) {
    final space = _Space();
    final speech = _Speech();
    final transport = _Transport();
    final speechDir = p.join(root, 'speech');
    final plan = SpeechPackDefinition(
      root: speechDir,
      id: 'voice',
      recognizer: const DownloadFile(
        url: 'https://huggingface.co/org/voice/resolve/first/speech.gguf',
        relativePath: 'speech.gguf',
        bytes: 3,
      ),
      checkpoint: const [],
      voices: const [],
      metadata: const {'manifest': 'v2'},
    );
    final job = plan.job;
    registerFallbackValue(job);
    when(() => space.availableBytes(root)).thenReturn(4000000);
    when(speech.read).thenReturn(plan);
    when(() => speech.stageRecognizer(plan)).thenAnswer((_) async {});
    when(() => speech.installed(plan)).thenAnswer((_) => installed);
    when(
      () => speech.staged(plan),
    ).thenAnswer((_) => Directory(job.directory).existsSync());
    when(() => speech.ready(plan)).thenAnswer((_) async => installed);
    when(() => speech.remove(plan, installed: true)).thenAnswer((_) async {
      installed = false;
    });
    when(() => speech.verifiedBytes(plan)).thenAnswer((_) async => 0);
    when(() => speech.volumePath).thenReturn(root);
    when(() => speech.publish(plan)).thenAnswer((_) async {
      installing.complete();
      await Completer<void>().future;
    });
    when(() => transport.start(any())).thenAnswer((call) {
      final transfer = call.positionalArguments.single as DownloadJob;
      final partial = File(
        '${transfer.targetPathFor(transfer.files.single)}.part',
      );
      partial.parent.createSync(recursive: true);
      partial.writeAsStringSync('partial');
      final pending = ScriptedRun();
      runs.add(pending);
      pending.cancelsWhenAsked();
      if (runs.length == 2 || transfer == job) started.complete();
      return pending.run;
    });
    downloads = AssetDownloadRepository(
      hashes: MockHashes(),
      modelsDir: p.join(root, 'models'),
      speechDir: speechDir,
      speechAssetsDir: null,
      downloader: transport,
      ledgerStore: ledger,
      diskSpace: space,
      speechStore: speech,
    );
  }
  final String root;
  bool installed = false;
  late final ledger = DownloadLedgerStore(
    path: p.join(root, 'models', 'downloads.json'),
  );
  late final AssetDownloadRepository downloads;
  final started = Completer<void>();
  final installing = Completer<void>();
  final runs = <ScriptedRun>[];
}

Future<void> main(List<String> args) async {
  final probe = Probe(args.first);
  final downloads = probe.downloads;
  await downloads.restore();
  if (args.last == 'reader') {
    probe.installed = true;
    final lease = await downloads.acquireSpeechPack() as SpeechPackInUse;
    stdout.writeln('reading');
    await stdin.drain<void>();
    await lease.release();
    await downloads.dispose();
    exit(0);
  }
  if (args.last == 'bundle') {
    final result = await downloads.downloadBundle(quant('model'), projector);
    if (result.model is! DownloadAccepted) throw StateError('${result.model}');
    await probe.started.future;
  } else {
    final result = await downloads.downloadSpeechPack();
    if (result.status != SpeechPackStatus.active) {
      throw StateError('${result.reason}');
    }
    await probe.started.future;
    await probe.runs.single.settle(const DownloadCompleted());
    await probe.installing.future;
  }
  stdout.writeln('owned ${probe.runs.length}');
  await stdin.drain<void>();
  // Exit with the transfer and its file locks still outstanding.
  exit(interruptedExitCode);
}
