import 'package:dart_mappable/dart_mappable.dart';
import 'package:tool_protocol/tool_protocol.dart';

part 'gpu_reservation.mapper.dart';

@MappableClass(discriminatorKey: 'state')
sealed class GpuBlock with GpuBlockMappable {
  const GpuBlock();
}

@MappableClass(discriminatorValue: 'unreadable')
final class GpuStateUnreadable extends GpuBlock
    with GpuStateUnreadableMappable {
  const GpuStateUnreadable(this.message);
  final String message;
}

/// The server persists a fresh token for each reservation. The wire id is
/// scoped to a connection and cannot recover a reservation after reconnect.
@MappableClass(discriminatorValue: 'reserved')
final class GpuHold extends GpuBlock with GpuHoldMappable {
  const GpuHold({required this.token, this.identity});
  final String token;
  final ToolCallIdentity? identity;
}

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

@MappableClass(discriminatorValue: 'bind')
final class BindGpuCall extends GpuCommand with BindGpuCallMappable {
  const BindGpuCall({required super.id, required this.identity});
  final ToolCallIdentity identity;
}

@MappableClass(discriminatorValue: 'release')
final class ReleaseGpuCall extends GpuCommand with ReleaseGpuCallMappable {
  const ReleaseGpuCall({required super.id, required this.identity});
  final ToolCallIdentity identity;
}

@MappableClass(discriminatorValue: 'recover')
final class RecoverGpu extends GpuCommand with RecoverGpuMappable {
  const RecoverGpu({required super.id, required this.token});
  final String token;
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

@MappableClass(discriminatorValue: 'recorded')
final class GpuCallRecorded extends GpuReply with GpuCallRecordedMappable {
  const GpuCallRecorded({
    required super.id,
    required this.identity,
    required this.released,
  });
  final ToolCallIdentity identity;
  final bool released;
}
