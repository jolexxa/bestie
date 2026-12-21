import 'package:intentions/intentions.dart';
import 'package:local_models_repository/src/models/quant_type.dart';
import 'package:local_models_repository/src/models/unsupported_reason.dart';
import 'package:model_profiles/model_profiles.dart';

/// What a Hugging Face repo offers to download.
@model
sealed class RepoResolution {
  const RepoResolution({required this.repo});

  /// `namespace/name`, spelled as the Hub spells it once it answered, or as
  /// asked for otherwise.
  final String repo;
}

/// The repo has complete GGUF quants to download, whether bestie can run
/// them or not.
@model
final class RepoResolved extends RepoResolution {
  const RepoResolved({
    required super.repo,
    required this.quants,
    this.projectors = const [],
    this.revision,
    this.architecture,
    this.profile,
    this.unrunnable,
    this.contextLength,
    this.parameterCount,
  });

  /// The commit every quant's files are pinned to.
  final String? revision;

  /// What the Hub read from the repo's GGUFs, when it read anything.
  final String? architecture;

  final ModelProfileId? profile;

  /// Why bestie cannot run this repo, when the Hub already makes that clear.
  /// Its quants remain available to download.
  final UnrunnableReason? unrunnable;

  final int? contextLength;

  final int? parameterCount;

  /// Smallest first.
  final List<RepoQuant> quants;
  final List<RepoProjector> projectors;
}

@model
final class RepoNotFound extends RepoResolution {
  const RepoNotFound({required super.repo});
}

/// The repo has no complete, sized GGUF quants to download.
@model
final class RepoNoQuants extends RepoResolution {
  const RepoNoQuants({required super.repo, required this.reason});

  final UnrunnableReason reason;
}

/// The Hub could not be asked, or did not answer usefully.
@model
final class RepoLookupFailed extends RepoResolution {
  const RepoLookupFailed({
    required super.repo,
    required this.message,
    this.access,
  });
  final HubAccessIssue? access;

  final String message;
}

@model
sealed class RepoDownload {
  const RepoDownload({
    required this.repo,
    required this.label,
    required this.files,
    this.revision,
  });
  final String repo;
  final String? revision;
  final String label;
  final List<RepoFile> files;
  String get downloadId => '$repo:${files.first.path}';
  int get sizeBytes => files.fold(0, (sum, file) => sum + file.sizeBytes);
}

@model
final class RepoQuant extends RepoDownload {
  const RepoQuant({
    required super.repo,
    required super.label,
    required super.files,
    super.revision,
    this.type,
  });
  final QuantType? type;
  QualityTier? get tier => type?.tier;
}

@model
final class RepoProjector extends RepoDownload {
  RepoProjector({
    required super.repo,
    required RepoFile file,
    super.revision,
    this.quantization,
  }) : super(label: file.path, files: [file]);
  final String? quantization;
}

/// One file of a quant.
@model
final class RepoFile {
  const RepoFile({
    required this.path,
    required this.url,
    required this.sizeBytes,
    this.sha256,
  });

  /// Relative to the repo root.
  final String path;

  final Uri url;

  final int sizeBytes;

  final String? sha256;
}

@model
enum HubAccessIssue {
  authentication,
  forbidden;

  static HubAccessIssue? fromStatus(int? status) => switch (status) {
    401 => authentication,
    403 => forbidden,
    _ => null,
  };

  String guidance([String? repo]) => switch (this) {
    authentication =>
      'Check the Hugging Face token in Config → Provider or HF_TOKEN. '
          'The repo may be private.',
    forbidden =>
      'Check token permissions and request access at '
          'https://huggingface.co${repo == null ? '' : '/$repo'}.',
  };
}
