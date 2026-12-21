import 'package:intentions/intentions.dart';
import 'package:local_models_repository/src/models/model_source.dart';
import 'package:local_models_repository/src/models/quant_type.dart';
import 'package:local_models_repository/src/models/unsupported_reason.dart';
import 'package:local_models_repository/src/support/model_family.dart';
import 'package:local_server_protocol/local_server_protocol.dart';

/// A GGUF on disk: a whole model, or the first file of a split one.
@model
sealed class LocalGguf {
  const LocalGguf({
    required this.id,
    required this.path,
    required this.displayName,
    required this.sizeBytes,
    required this.fingerprint,
    required this.source,
  });

  /// A slug of the model's name plus [fingerprint]; the same file keeps it
  /// across scans and restarts.
  final String id;

  /// Absolute path to the GGUF, or to a split model's first file.
  final String path;

  final String displayName;

  /// Every file of a split model together.
  final int sizeBytes;

  /// Eight hex digits from the file size and header bytes.
  final String fingerprint;

  final ModelSource source;

  LocalGguf withSource(ModelSource source);
}

@model
final class LocalProjector extends LocalGguf {
  const LocalProjector({
    required super.id,
    required super.path,
    required super.displayName,
    required super.sizeBytes,
    required super.fingerprint,
    required super.source,
    required this.capabilities,
    this.quantization,
    this.checkpoint,
  });
  final ProjectorCapabilities capabilities;
  final String? quantization;
  final String? checkpoint;

  @override
  LocalProjector withSource(ModelSource source) => LocalProjector(
    id: id,
    path: path,
    displayName: displayName,
    sizeBytes: sizeBytes,
    fingerprint: fingerprint,
    source: source,
    capabilities: capabilities,
    quantization: quantization,
    checkpoint: checkpoint,
  );
}

@model
final class ProjectorCapabilities {
  const ProjectorCapabilities({
    this.visionArchitecture,
    this.outputWidth,
    this.audioArchitecture,
    this.hasVisionEncoder,
    this.hasAudioEncoder,
  });
  final int? outputWidth;
  final String? visionArchitecture;
  final String? audioArchitecture;
  final bool? hasVisionEncoder;
  final bool? hasAudioEncoder;
}

@model
sealed class LocalModel extends LocalGguf {
  const LocalModel({
    required super.id,
    required super.path,
    required super.displayName,
    required super.sizeBytes,
    required super.fingerprint,
    required super.source,
  });

  @override
  LocalModel withSource(ModelSource source);

  /// This model with a user's reasoning choice applied, or the detected one
  /// restored when [override] is null.
  LocalModel withReasoningOverride(ModelReasoning? override);

  /// The model index entry the inference server loads it from, or null when
  /// the model cannot run.
  ModelIndexEntry? get indexEntry;
}

/// A structurally valid model that may still need a prompt profile.
@model
final class ValidModel extends LocalModel {
  const ValidModel({
    required super.id,
    required super.path,
    required super.displayName,
    required super.sizeBytes,
    required super.fingerprint,
    required super.source,
    required this.resolution,
    required this.architecture,
    required this.quant,
    required this.contextLength,
    required this.sampling,
    this.parameterCount,
    this.checkpoint,
    this.embeddingWidth,
    ModelReasoning? reasoning,
  }) : _override = reasoning;

  /// The prompt format the server uses for it.
  final ProfileMatch resolution;

  ModelProfileId? get profile => switch (resolution) {
    ProfileMatched(:final profile) => profile,
    ProfileUnmatched() => null,
  };

  final ModelArchitecture architecture;
  final int? embeddingWidth;

  final ModelQuantization quant;

  /// The context the model was trained for.
  final int contextLength;

  final int? parameterCount;
  final String? checkpoint;

  /// What the profile and chat template say the model can do.
  ModelReasoning get detectedReasoning => switch (resolution) {
    ProfileMatched(:final reasoning) => reasoning,
    ProfileUnmatched() => const ModelReasoningNone(),
  };

  /// [detectedReasoning], unless the user chose otherwise.
  final ModelReasoning? _override;
  ModelReasoning get reasoning => _override ?? detectedReasoning;

  ValidModel selecting(ModelProfileId? id) =>
      _copy(resolution: resolution.selecting(id));

  /// The sampling the model's author recommends.
  final ModelSamplingDefaults sampling;

  @override
  ValidModel withSource(ModelSource source) => _copy(source: source);

  @override
  ValidModel withReasoningOverride(ModelReasoning? override) =>
      _copy(reasoning: override ?? detectedReasoning);

  ValidModel _copy({
    ModelSource? source,
    ModelReasoning? reasoning,
    ProfileMatch? resolution,
  }) => ValidModel(
    id: id,
    path: path,
    displayName: displayName,
    sizeBytes: sizeBytes,
    fingerprint: fingerprint,
    source: source ?? this.source,
    resolution: resolution ?? this.resolution,
    architecture: architecture,
    embeddingWidth: embeddingWidth,
    quant: quant,
    contextLength: contextLength,
    reasoning: reasoning ?? _override,
    sampling: sampling,
    parameterCount: parameterCount,
    checkpoint: checkpoint,
  );

  @override
  ModelIndexEntry? get indexEntry => profile == null
      ? null
      : ModelIndexEntry(
          localId: id,
          path: path,
          displayName: displayName,
          profileId: profile!,
          architecture: architecture.identifier,
          fileType: quant.label,
          sizeBytes: sizeBytes,
          parameterCount: parameterCount,
          trainedContextLength: contextLength,
          reasoning: reasoning,
          defaultSampling: sampling,
          provenance: source.provenance,
          fingerprint: fingerprint,
        );
}

/// A GGUF bestie cannot run, kept in the library so the user sees why.
@model
final class UnsupportedModel extends LocalModel {
  const UnsupportedModel({
    required super.id,
    required super.path,
    required super.displayName,
    required super.sizeBytes,
    required super.fingerprint,
    required super.source,
    required this.reason,
  });

  final UnsupportedReason reason;

  @override
  UnsupportedModel withSource(ModelSource source) => UnsupportedModel(
    id: id,
    path: path,
    displayName: displayName,
    sizeBytes: sizeBytes,
    fingerprint: fingerprint,
    source: source,
    reason: reason,
  );

  @override
  UnsupportedModel withReasoningOverride(ModelReasoning? override) => this;

  @override
  ModelIndexEntry? get indexEntry => null;
}
