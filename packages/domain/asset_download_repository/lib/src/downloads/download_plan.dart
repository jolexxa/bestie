import 'package:hugging_face_client/hugging_face_client.dart';
import 'package:intentions/intentions.dart';
import 'package:local_models_repository/local_models_repository.dart';
import 'package:model_downloader/model_downloader.dart';
import 'package:model_index_store/model_index_store.dart';
import 'package:path/path.dart' as p;

/// A download record checked against the models folder: its repo is a real
/// Hub id and every file lands inside the repo's folder, at the [paths]
/// worked out here and nowhere else.
@model
final class DownloadPlan {
  const DownloadPlan._({
    required this.record,
    required this.directory,
    required this.modelsDir,
    required this.assembly,
  });

  /// [record] as a plan under [modelsDir], or why it cannot be one. [paths]
  /// reads [modelsDir] the way the filesystem it sits on does.
  static DownloadPlanResult of(
    DownloadRecord record, {
    required String modelsDir,
    required p.Context paths,
  }) {
    final directory = paths.join(modelsDir, record.repo);
    final unsafe = record.files.where(
      (file) =>
          file.bytes <= 0 ||
          file.path.contains('\x00') ||
          Uri.tryParse(file.url) == null ||
          !paths.isRelative(file.path) ||
          file.path.contains(r'\') ||
          file.path.contains(':') ||
          file.path
              .split('/')
              .any(
                (part) =>
                    part.isEmpty ||
                    part == '.' ||
                    part == '..' ||
                    part.endsWith('.') ||
                    part.endsWith(' '),
              ) ||
          !paths.isWithin(directory, paths.join(directory, file.path)),
    );
    return switch (RepoId.tryParse(record.repo)) {
      null => DownloadPlanInvalid(InvalidRepoId(record.repo)),
      _ when record.files.isEmpty => const DownloadPlanInvalid(
        NoDownloadFiles(),
      ),
      _ when unsafe.isNotEmpty => DownloadPlanInvalid(
        InvalidFilePath(unsafe.first.path),
      ),
      _ => DownloadPlanned(
        DownloadPlan._(
          record: record,
          directory: directory,
          modelsDir: modelsDir,
          assembly: GgufAssembly.fromSources([
            for (final file in record.files)
              GgufFileName(
                paths.normalize(paths.join(directory, file.path)),
                paths: paths,
              ),
          ]),
        ),
      ),
    };
  }

  /// As the ledger last recorded it.
  final DownloadRecord record;

  /// The repo's folder under the models folder.
  final String directory;
  final String modelsDir;

  final GgufAssembly assembly;

  List<String> get paths => [...assembly.sources, ...assembly.outputs];

  /// Existing one-file downloads eligible for adoption after a digest match.
  Iterable<DownloadRecordFile> get companions sync* {
    for (final path in assembly.companions) {
      yield record.files[assembly.sources.indexOf(path)];
    }
  }

  String get id => record.id;

  String get firstPath => assembly.first.path;

  int get totalBytes => record.files.fold(0, (sum, file) => sum + file.bytes);

  DownloadedSource get source => DownloadedSource(
    downloadId: record.id,
    companionId: record.companionId,
    repo: record.repo,
    revision: record.revision,
    file: record.files.first.path,
  );

  DownloadJob get job => DownloadJob(
    directory: directory,
    verificationRoot: modelsDir,
    files: [
      for (final file in record.files)
        DownloadFile(
          url: file.url,
          relativePath: file.path,
          bytes: file.bytes,
          sha256: file.sha256,
        ),
    ],
  );

  DownloadPlan withRecord(DownloadRecord record) => DownloadPlan._(
    record: record,
    directory: directory,
    modelsDir: modelsDir,
    assembly: assembly,
  );
}

@model
sealed class DownloadPlanResult {
  const DownloadPlanResult();
}

@model
final class DownloadPlanned extends DownloadPlanResult {
  const DownloadPlanned(this.plan);

  final DownloadPlan plan;
}

@model
final class DownloadPlanInvalid extends DownloadPlanResult {
  const DownloadPlanInvalid(this.reason);

  final InvalidDownload reason;
}
