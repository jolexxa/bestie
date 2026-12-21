import 'package:dart_mappable/dart_mappable.dart';
import 'package:local_server_protocol/src/models/kv_cache_type.dart';
import 'package:local_server_protocol/src/models/model_index.dart';

part 'model_status.mapper.dart';

/// Where the server is in getting a model ready to serve.
@MappableClass(caseStyle: CaseStyle.snakeCase, discriminatorKey: 'state')
sealed class ModelStatus with ModelStatusMappable {
  const ModelStatus();
}

/// No model is loaded.
@MappableClass(discriminatorValue: 'unloaded')
final class ModelUnloaded extends ModelStatus with ModelUnloadedMappable {
  const ModelUnloaded();
}

/// The server is working out how much context fits on the device.
@MappableClass(caseStyle: CaseStyle.snakeCase, discriminatorValue: 'fitting')
final class ModelFitting extends ModelStatus with ModelFittingMappable {
  const ModelFitting({required this.localId, this.projectorId});
  final String? projectorId;

  final String localId;
}

/// The weights are being loaded.
@MappableClass(caseStyle: CaseStyle.snakeCase, discriminatorValue: 'loading')
final class ModelLoading extends ModelStatus with ModelLoadingMappable {
  const ModelLoading({
    required this.localId,
    required this.progress,
    this.projectorId,
  });
  final String? projectorId;

  final String localId;

  /// From 0 to 1.
  final double progress;
}

/// Where the loaded vision encoder runs.
@MappableEnum()
enum ProjectorPlacement { cpu, gpu }

/// The model serves completions.
@MappableClass(caseStyle: CaseStyle.snakeCase, discriminatorValue: 'ready')
final class ModelReady extends ModelStatus with ModelReadyMappable {
  const ModelReady({
    required this.identity,
    required this.contextSize,
    required this.maxAgents,
    required this.deviceBytes,
    this.placement,
  });

  final ProjectorPlacement? placement;

  bool get supportsImages =>
      placement != null &&
      identity.projector != null &&
      identity.profileId.supportsImagePrompts;

  final LocalLoadIdentity identity;
  String get localId => identity.localId;

  /// The context the fit settled on, shared by every agent.
  final int contextSize;

  final int maxAgents;

  /// Device memory the loaded model occupies.
  final int deviceBytes;
}

/// The last load did not finish.
@MappableClass(caseStyle: CaseStyle.snakeCase, discriminatorValue: 'failed')
final class ModelFailed extends ModelStatus with ModelFailedMappable {
  const ModelFailed({required this.identity, required this.reason});

  final LocalLoadIdentity identity;
  String get localId => identity.localId;

  final String reason;
}

/// The body of a request to load a model.
@MappableClass(caseStyle: CaseStyle.snakeCase)
final class ModelLoadRequest with ModelLoadRequestMappable {
  const ModelLoadRequest({
    required this.identity,
    required this.maxAgents,
    this.contextCap,
    this.kvCacheType = KvCacheType.q8_0,
  });

  final LocalLoadIdentity identity;
  String get localId => identity.localId;

  final int maxAgents;

  /// The most context to fit, or null to fit as much as the device allows.
  final int? contextCap;

  /// How the KV cache stores what it holds.
  final KvCacheType kvCacheType;
}
