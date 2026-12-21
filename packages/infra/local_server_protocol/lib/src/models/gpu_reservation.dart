import 'package:dart_mappable/dart_mappable.dart';

part 'gpu_reservation.mapper.dart';

@MappableClass(discriminatorKey: 'action')
sealed class GpuCommand with GpuCommandMappable {
  const GpuCommand({required this.id});
  final int id;
}

@MappableClass(caseStyle: CaseStyle.snakeCase, discriminatorValue: 'reserve')
final class ReserveGpu extends GpuCommand with ReserveGpuMappable {
  const ReserveGpu({required super.id, required this.maxSnapshotBytes});
  final int maxSnapshotBytes;
}

@MappableClass(discriminatorValue: 'return')
final class ReturnGpu extends GpuCommand with ReturnGpuMappable {
  const ReturnGpu({required super.id, this.confirmed = true});

  /// False if the client lost contact with a job before it finished.
  final bool confirmed;
}

@MappableClass(discriminatorKey: 'result')
sealed class GpuReply with GpuReplyMappable {
  const GpuReply({required this.id});
  final int id;
}

@MappableClass(caseStyle: CaseStyle.snakeCase, discriminatorValue: 'reserved')
final class GpuReserved extends GpuReply with GpuReservedMappable {
  const GpuReserved({required super.id, required this.snapshotBytes});
  final int snapshotBytes;
}

@MappableClass(discriminatorValue: 'returned')
final class GpuReturned extends GpuReply with GpuReturnedMappable {
  const GpuReturned({required super.id});
}

@MappableClass(discriminatorValue: 'refused')
final class GpuRefused extends GpuReply with GpuRefusedMappable {
  const GpuRefused({required super.id, required this.message});
  final String message;
}

@MappableClass(discriminatorValue: 'recovery_required')
final class GpuRecoveryRequired extends GpuReply
    with GpuRecoveryRequiredMappable {
  const GpuRecoveryRequired({required super.id, required this.message});
  final String message;
}
