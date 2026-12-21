import 'package:intentions/intentions.dart';
import 'package:local_models_repository/src/local_models_repository.dart';
import 'package:local_models_repository/src/models/local_model.dart';
import 'package:local_models_repository/src/models/model_source.dart';
import 'package:local_models_repository/src/models/preferences.dart';
import 'package:local_models_repository/src/models/projector_match.dart';
import 'package:local_models_repository/src/models/repo_resolution.dart';
import 'package:local_models_repository/src/support/model_family.dart';

@PartOf(LocalModelsRepository)
class ProjectorMatcher {
  const ProjectorMatcher();

  ProjectorResolution resolve(
    ValidModel model,
    ProjectorSelection selection,
    List<LocalProjector> installed,
  ) {
    final matches = [
      for (final projector in installed) evaluate(model, projector),
    ];
    final active = switch (selection) {
      DisabledProjector() => null,
      SelectedProjector(:final id) =>
        matches
            .where((m) => m is! IncompatibleProjector && m.projector.id == id)
            .firstOrNull
            ?.projector,
      AutomaticProjector() => _automatic(model, matches),
    };
    return ProjectorResolution(
      selection: selection,
      matches: List.unmodifiable(matches),
      active: active,
    );
  }

  LocalProjector? _automatic(ValidModel model, List<ProjectorMatch> matches) {
    final bundled = matches
        .whereType<BundledProjector>()
        .map((m) => m.projector)
        .toList();
    if (bundled.isEmpty) {
      return matches.whereType<MatchingCheckpoint>().singleOrNull?.projector;
    }
    if (model.source case DownloadedSource(companionId: final preferred?)) {
      for (final projector in bundled) {
        if (projector.source case DownloadedSource(
          downloadId: final id,
        ) when id == preferred) {
          return projector;
        }
      }
    }
    int depth(LocalProjector item) =>
        (item.source as DownloadedSource).file.split('/').length;
    int compare(LocalProjector a, LocalProjector b) {
      final directory = depth(b).compareTo(depth(a));
      if (directory != 0) return directory;
      return projectorRank(
        a.quantization,
      ).compareTo(projectorRank(b.quantization));
    }

    bundled.sort(compare);
    if (bundled.length > 1 && compare(bundled.first, bundled[1]) == 0) {
      return null;
    }
    return bundled.first;
  }

  ProjectorMatch evaluate(ValidModel model, LocalProjector projector) {
    final caps = projector.capabilities;
    if (caps.hasVisionEncoder == false ||
        caps.hasVisionEncoder == null && caps.hasAudioEncoder == true) {
      return IncompatibleProjector(projector, 'No vision encoder');
    }
    if (caps.hasVisionEncoder != true) return UnverifiedProjector(projector);
    final family = switch (model.architecture) {
      KnownArchitecture(:final family) => family,
      AnyArchitecture() => null,
    };
    final qwen =
        family == ArchitectureFamily.qwen4exp ||
        family == ArchitectureFamily.qwen35;
    if (qwen &&
        caps.outputWidth != null &&
        model.embeddingWidth != null &&
        caps.outputWidth != model.embeddingWidth) {
      return IncompatibleProjector(projector, 'Different embedding widths');
    }
    final vision = caps.visionArchitecture;
    if (qwen &&
            const {
              'gemma4v',
              'gemma4uv',
              'pixtral',
              'nemotron_v2_vl',
            }.contains(vision) ||
        family == ArchitectureFamily.gemma4 && vision == 'qwen3vl_merger') {
      return IncompatibleProjector(projector, 'Different vision architecture');
    }
    final checkpoint = _normalize(model.checkpoint);
    final other = _normalize(projector.checkpoint);
    final same = checkpoint.isNotEmpty && checkpoint == other;
    final source = model.source;
    final candidate = projector.source;
    if (source is DownloadedSource &&
        candidate is DownloadedSource &&
        source.repo == candidate.repo) {
      final bundled =
          source.revision != null &&
          source.revision == candidate.revision &&
          isCompanionPath(source.file, candidate.file) &&
          (source.companionId == candidate.downloadId ||
              same ||
              checkpoint.isEmpty ||
              other.isEmpty);
      return bundled
          ? BundledProjector(projector)
          : UnverifiedProjector(projector);
    }
    if (same && checkpoint.contains(RegExp('[0-9]'))) {
      return MatchingCheckpoint(projector);
    }
    return UnverifiedProjector(projector);
  }

  String _normalize(String? name) =>
      (name ?? '').toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');
}
