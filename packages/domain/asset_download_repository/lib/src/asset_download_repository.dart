import 'package:asset_download_repository/src/downloads/asset_transfers.dart';
import 'package:asset_download_repository/src/downloads/download_queue.dart';
import 'package:asset_download_repository/src/downloads/ledger_writer.dart';
import 'package:asset_download_repository/src/downloads/model_installer.dart';
import 'package:asset_download_repository/src/downloads/ownership.dart';
import 'package:asset_download_repository/src/speech_installation.dart';
import 'package:asset_download_repository/src/speech_pack.dart';
import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart';
import 'package:clock/clock.dart';
import 'package:file/file.dart';
import 'package:file/local.dart';
import 'package:file_hash_data_source/file_hash_data_source.dart';
import 'package:gguf_io/gguf_io.dart';
import 'package:hugging_face_client/hugging_face_client.dart';
import 'package:intentions/intentions.dart';
import 'package:local_models_repository/local_models_repository.dart';
import 'package:model_downloader/model_downloader.dart';
import 'package:model_index_store/model_index_store.dart';
import 'package:rxdart/rxdart.dart';

/// The application's only transfer owner, shared by all sessions.
@repository
class AssetDownloadRepository {
  AssetDownloadRepository({
    required String modelsDir,
    required String speechDir,
    required String? speechAssetsDir,
    required ModelDownloader downloader,
    required FileHashDataSource hashes,
    required DownloadLedgerStore ledgerStore,
    required DiskSpaceDataSource diskSpace,
    FileSystem fileSystem = const LocalFileSystem(),
    Clock clock = const Clock(),
    SpeechPackStore? speechStore,
  }) : _downloader = downloader,
       _transfers = AssetTransfers(downloader, hashes) {
    final ledger = LedgerWriter(ledgerStore, clock);
    final ownership = DownloadOwnership(ledgerStore, fileSystem);
    final slots = DownloadSlots();
    _queue = DownloadQueue(
      modelsDir: fileSystem.path.normalize(modelsDir),
      downloader: _transfers,
      installer: ModelInstaller(
        GgufReader(fileSystem: fileSystem),
        GgufWriter(fileSystem: fileSystem),
      ),
      ledger: ledger,
      fileSystem: fileSystem,
      ownership: ownership,
      slots: slots,
    );
    _speech = SpeechInstallation(
      store:
          speechStore ??
          SpeechPackStore(
            assets: speechAssetsDir,
            hasher: _transfers.inspectionHasher,
            root: fileSystem.path.normalize(speechDir),
            fileSystem: fileSystem,
          ),
      downloader: _transfers,
      ledger: ledger,
      ownership: ownership,
      slots: slots,
      diskSpace: diskSpace,
    );
  }

  final ModelDownloader _downloader;
  final AssetTransfers _transfers;
  late final DownloadQueue _queue;
  late final SpeechInstallation _speech;

  ModelDownloads get models => _queue.models;
  Future<LedgerRestoreResult> restore() => _queue.restore();

  void setHubToken(String? token) =>
      _downloader.configureAccess(origin: HubClient.origin, token: token);

  Future<DownloadRequestResult> download(RepoDownload quant) =>
      _queue.enqueue(_recordOf(quant));

  Future<BundleDownloadResult> downloadBundle(
    RepoQuant model,
    RepoProjector projector,
  ) => _queue.bundle(
    _recordOf(model, companionId: projector.downloadId),
    _recordOf(projector),
  );

  CancelDownloadResult cancel(String id) => _queue.cancel(id);
  Future<ResumeDownloadResult> resume(String id) => _queue.resume(id);
  Future<DiscardDownloadResult> discardDownload(String id) =>
      _queue.discard(id);

  Future<DeleteModelResult> deleteModel(LocalGguf? asset) async =>
      switch (asset) {
        LocalGguf(source: ScannedSource(:final root)) => DeleteRefusedScanned(
          root: root,
        ),
        LocalGguf(:final path, source: UntrackedSource()) =>
          DeleteRefusedUntracked(path: path),
        LocalGguf(:final DownloadedSource source) => _queue.deleteCompleted(
          source,
        ),
        null => const NothingToDelete(),
      };

  SpeechPackState get speechPack => _speech.states.value;
  ValueStream<SpeechPackState> get speechPacks => _speech.states;
  Future<SpeechPackState> refreshSpeechPack() => _speech.refresh();
  Future<bool> hasSpeechPackFiles() => _speech.hasFiles();
  Future<SpeechPackAccess> acquireSpeechPack() => _speech.acquire();
  Future<SpeechPackState> downloadSpeechPack() => _speech.download();
  Future<SpeechPackState> pauseSpeechPack() => _speech.pause();
  Future<SpeechPackState> removeSpeechPack() => _speech.remove();

  Future<void> dispose() async {
    try {
      await Future.wait([_queue.dispose(), _speech.dispose()]);
    } finally {
      _transfers.dispose();
    }
  }

  static DownloadRecord _recordOf(RepoDownload quant, {String? companionId}) =>
      DownloadRecord(
        companionId: companionId,
        kind: quant is RepoProjector
            ? DownloadKind.projector
            : DownloadKind.model,
        id: quant.downloadId,
        repo: quant.repo,
        revision: quant.revision,
        quant: quant.label,
        status: DownloadRecordStatus.pending,
        files: [
          for (final file in quant.files)
            DownloadRecordFile(
              path: file.path,
              url: '${file.url}',
              bytes: file.sizeBytes,
              sha256: file.sha256,
            ),
        ],
      );
}
