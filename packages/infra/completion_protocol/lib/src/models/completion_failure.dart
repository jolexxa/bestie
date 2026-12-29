import 'package:meta/meta.dart';
import 'package:prompt_content_protocol/prompt_content_protocol.dart';

/// The broad category of a failed completion.
enum CompletionFailureKind {
  network,
  auth,
  rateLimit,
  badRequest,
  contextLengthExceeded,
  server,
  malformedResponse,
  cancelled,
}

/// Why a remote request did not produce a usable result.
@immutable
final class CompletionFailure {
  const CompletionFailure({
    required this.kind,
    required this.message,
    this.image,
    this.promptTokens,
    this.effectiveLimit,
  });

  final ImageRejection? image;
  final int? promptTokens;
  final int? effectiveLimit;

  final CompletionFailureKind kind;

  final String message;

  @override
  bool operator ==(Object other) =>
      other is CompletionFailure &&
      other.kind == kind &&
      other.message == message &&
      other.image == image &&
      other.promptTokens == promptTokens &&
      other.effectiveLimit == effectiveLimit;

  @override
  int get hashCode =>
      Object.hash(kind, message, image, promptTokens, effectiveLimit);

  @override
  String toString() => 'CompletionFailure(${kind.name}): $message';
}
