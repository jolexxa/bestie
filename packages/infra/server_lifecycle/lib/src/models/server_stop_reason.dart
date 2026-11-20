import 'package:dart_mappable/dart_mappable.dart';

part 'server_stop_reason.mapper.dart';

/// Why a server stopped.
@MappableEnum(caseStyle: CaseStyle.snakeCase)
enum ServerStopReason {
  /// Its last connection closed.
  drained,

  /// Nothing connected within the startup grace.
  unclaimed,

  /// Nothing connected for its idle timeout.
  idle,

  /// The process was asked to stop.
  requested,

  /// Something it serves with, such as an inference engine, is gone.
  @MappableValue('engine_lost')
  dependencyLost,
}
