import 'package:intentions/intentions.dart';

@model
sealed class GpuAccess {
  const GpuAccess();
}

@model
final class GpuAcquired extends GpuAccess {
  const GpuAcquired(this.id, {required this.evicted});
  final int id;
  final bool evicted;
}

@model
final class GpuUnavailable extends GpuAccess {
  const GpuUnavailable(this.message);
  final String message;
}

@model
sealed class GpuRelease {
  const GpuRelease();
}

@model
final class GpuReleased extends GpuRelease {
  const GpuReleased();
}

@model
final class GpuReleaseFailed extends GpuRelease {
  const GpuReleaseFailed(this.message);
  final String message;
}

@model
sealed class ModelResume {
  const ModelResume(this.id);
  final int id;
}

@model
final class ModelResumeStarted extends ModelResume {
  const ModelResumeStarted(super.id);
}

@model
final class ModelResumeFinished extends ModelResume {
  const ModelResumeFinished(super.id, this.result);
  final GpuRelease result;
}
