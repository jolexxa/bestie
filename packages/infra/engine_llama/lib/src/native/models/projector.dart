/// The same placement and encoder settings are used for prediction and loading.
final class ProjectorOptions {
  const ProjectorOptions({
    required this.path,
    required this.threads,
    this.gpuDevice,
  });

  final String path;
  final int threads;

  /// Null selects host execution.
  final String? gpuDevice;
}

sealed class ProjectorEstimate {
  const ProjectorEstimate();
}

final class ProjectorMemory extends ProjectorEstimate {
  const ProjectorMemory({
    required this.options,
    required this.hostBytes,
    required this.gpuBytes,
    required this.shared,
  });

  final ProjectorOptions options;
  final int hostBytes;
  final int gpuBytes;
  final bool shared;

  int onGpu(String name) => name == options.gpuDevice ? gpuBytes : 0;

  int get hostReservation => hostBytes + (shared ? gpuBytes : 0);
}

final class ProjectorEstimateFailed extends ProjectorEstimate {
  const ProjectorEstimateFailed(this.message);
  final String message;
}
