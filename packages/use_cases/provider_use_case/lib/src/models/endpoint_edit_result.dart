import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';
import 'package:meta/meta.dart';

part 'endpoint_edit_result.mapper.dart';

/// How saving a generic endpoint went.
@model
sealed class EndpointSaveResult {
  const EndpointSaveResult();
}

@immutable
@model
@MappableClass()
final class EndpointSaved extends EndpointSaveResult
    with EndpointSavedMappable {
  const EndpointSaved(this.id);

  final String id;
}

@immutable
@model
@MappableClass()
final class EndpointSaveRejected extends EndpointSaveResult
    with EndpointSaveRejectedMappable {
  const EndpointSaveRejected(this.message);

  final String message;
}

@immutable
@model
@MappableClass()
final class EndpointSaveMissing extends EndpointSaveResult
    with EndpointSaveMissingMappable {
  const EndpointSaveMissing();
}

/// How deleting a generic endpoint went.
@model
sealed class EndpointDeleteResult {
  const EndpointDeleteResult();
}

@immutable
@model
@MappableClass()
final class EndpointDeleted extends EndpointDeleteResult
    with EndpointDeletedMappable {
  const EndpointDeleted({required this.selectedModelWasRemoved});

  final bool selectedModelWasRemoved;
}

@immutable
@model
@MappableClass()
final class EndpointDeleteMissing extends EndpointDeleteResult
    with EndpointDeleteMissingMappable {
  const EndpointDeleteMissing();
}

@model
final class EndpointSaveFailed extends EndpointSaveResult {
  const EndpointSaveFailed(this.message);
  final String message;
}

@model
final class EndpointDeleteFailed extends EndpointDeleteResult {
  const EndpointDeleteFailed(this.message);
  final String message;
}
