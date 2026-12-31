import 'package:asset_download_repository/src/asset_download_repository.dart';
import 'package:file_hash_data_source/file_hash_data_source.dart';
import 'package:file_verification/file_verification.dart';
import 'package:intentions/intentions.dart';
import 'package:model_downloader/model_downloader.dart';

/// Answers the same digest requests during transfer and offline inspection.
@PartOf(AssetDownloadRepository)
class AssetTransfers {
  AssetTransfers(this._downloader, this._hashes) {
    _inspections.events.listen(_answer);
  }

  final ModelDownloader _downloader;
  final FileHashDataSource _hashes;
  final _inspections = FileHashRequests();

  FileHasher get inspectionHasher => _inspections.client;

  DownloadRun start(DownloadJob job) {
    final run = _downloader.start(job);
    run.hashRequests.listen(_answer);
    return run;
  }

  Future<void> _answer(FileHashRequest request) async {
    final FileHashResult result;
    try {
      result = await _hashes.sha256Of(
        request.path,
        cancellation: request.cancellation,
      );
    } on Object {
      // A failed request must still release its waiting worker.
      request.respond(const FileHashFailed());
      return;
    }
    request.respond(result);
  }

  void dispose() => _inspections.close();
}
