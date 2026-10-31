import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';

part 'config_text_result.mapper.dart';

/// Outcome of applying typed text to a config address.
@model
sealed class ConfigTextResult {
  const ConfigTextResult();
}

/// The text parsed and validated, and the value was staged or committed.
@model
final class ConfigTextApplied extends ConfigTextResult {
  const ConfigTextApplied();
}

/// The text was refused; [message] says why.
@model
@MappableClass()
final class ConfigTextRejected extends ConfigTextResult
    with ConfigTextRejectedMappable {
  const ConfigTextRejected(this.message);

  final String message;
}
