import 'package:cancellation/cancellation.dart';
import 'package:completion_protocol/src/launch_permit.dart';
import 'package:completion_protocol/src/models/completion_request.dart';
import 'package:meta/meta.dart';

/// Counts a fully assembled prompt without starting generation or reserving
/// context. An unavailable count is a normal outcome.
// ignore: one_member_abstracts
abstract interface class PromptMeasurer {
  /// Stop work when [cancellationToken] signals cancellation.
  /// Report measurement failures as [MeasurementUnavailable].
  Future<PromptMeasurement> measure(
    CompletionRequest request, {
    required CancellationToken cancellationToken,
    LaunchPermit? permit,
  });
}

@immutable
sealed class PromptMeasurement {
  const PromptMeasurement();
}

sealed class PromptTokenCount extends PromptMeasurement {
  const PromptTokenCount(this.tokens, {this.effectiveLimit})
    : assert(tokens >= 0, 'A token count cannot be negative.'),
      assert(
        effectiveLimit == null || effectiveLimit >= 0,
        'A context limit cannot be negative.',
      );

  final int tokens;

  /// The agent's context limit at measurement time. It can change before
  /// admission on a backend that shares context across agents.
  final int? effectiveLimit;
}

final class ExactTokenCount extends PromptTokenCount {
  const ExactTokenCount(super.tokens, {super.effectiveLimit});
}

final class EstimatedTokenCount extends PromptTokenCount {
  const EstimatedTokenCount(super.tokens, {super.effectiveLimit});
}

final class MeasurementUnavailable extends PromptMeasurement {
  const MeasurementUnavailable();
}
