import 'package:intentions/intentions.dart';
import 'package:local_server_protocol/local_server_protocol.dart';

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

@model
sealed class GpuRecovery {
  const GpuRecovery();
}

@model
final class GpuVerificationNeeded extends GpuRecovery {
  const GpuVerificationNeeded(this.hold);
  final GpuHold hold;
}

@model
final class GpuRecoveryComplete extends GpuRecovery {
  const GpuRecoveryComplete(this.message);
  final String message;
}

@model
final class GpuRecoveryFailed extends GpuRecovery {
  const GpuRecoveryFailed(this.message);
  final String message;
}
