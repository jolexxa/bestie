import 'package:asset_download_repository/src/downloads/asset_transfers.dart';
import 'package:cancellation/cancellation.dart';
import 'package:file/memory.dart';
import 'package:file_verification/file_verification.dart';
import 'package:mocktail/mocktail.dart';
import 'package:model_downloader/model_downloader.dart';
import 'package:test/test.dart';

import '../support/download_fixtures.dart';

class _Downloader extends Mock implements ModelDownloader {}

void main() {
  late _Downloader downloader;
  late MockHashes hashes;
  late AssetTransfers transfers;

  setUp(() {
    downloader = _Downloader();
    hashes = MockHashes();
    transfers = AssetTransfers(downloader, hashes);
  });

  tearDown(() => transfers.dispose());

  test('answers a download request without a progress subscriber', () async {
    const job = DownloadJob(directory: '/models', files: []);
    final run = MockDownloadRun();
    final cancellation = CancellationTokenSource();
    final requests = FileHashRequests(cancellation: cancellation.token);
    addTearDown(requests.close);
    when(() => downloader.start(job)).thenReturn(run);
    when(() => run.hashRequests).thenAnswer((_) => requests.events);
    when(
      () => hashes.sha256Of('/model.part', cancellation: cancellation.token),
    ).thenAnswer((_) async => const FileHashed('digest'));

    expect(transfers.start(job), same(run));
    final result = await requests.client.sha256Of(
      MemoryFileSystem.test().file('/model.part'),
      cancellation: CancellationToken.none,
    );

    expect((result as FileHashed).digest, 'digest');
    verifyNever(() => run.progress);
  });

  test('an adapter failure releases the waiting inspection', () async {
    when(
      () => hashes.sha256Of('/model', cancellation: CancellationToken.none),
    ).thenThrow(StateError('unavailable'));
    final result = await transfers.inspectionHasher.sha256Of(
      MemoryFileSystem.test().file('/model'),
      cancellation: CancellationToken.none,
    );
    expect(result, isA<FileHashFailed>());
  });
}
