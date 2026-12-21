import 'package:dart_mappable/dart_mappable.dart';
import 'package:tool_protocol/src/models/contribution.dart';

part 'tool_call_response.mapper.dart';

/// What stands between a failure's message and the content told under it.
const String messageSeparator = '\n\n';

/// An image in the conversation that owns this response.
@MappableClass()
final class ImageRef with ImageRefMappable {
  const ImageRef({
    required this.digest,
    required this.mediaType,
    required this.byteCount,
  });

  final String digest;
  final String mediaType;
  final int byteCount;
}

/// A terminal answer to one tool call. Its job may continue in the background.
@MappableClass(discriminatorKey: 'type')
sealed class ToolCallResponse with ToolCallResponseMappable {
  const ToolCallResponse({
    required this.callId,
    required this.toolName,
    this.contribution,
    this.elapsedMs,
  });

  final String callId;
  final String toolName;

  /// What the work produced besides its answer, however it ended.
  final Contribution? contribution;

  final int? elapsedMs;

  /// Text a formatter or compatibility projection presents to the model.
  String get modelText => switch (this) {
    ToolCallSucceeded(:final content) => content,
    ToolCallFailed(:final message, :final content) =>
      content.isEmpty ? message : '$message$messageSeparator$content',
    ToolCallCanceled(:final message) => message,
  };
}

@MappableClass(discriminatorValue: 'ok')
base class ToolCallSucceeded extends ToolCallResponse
    with ToolCallSucceededMappable {
  const ToolCallSucceeded({
    required super.callId,
    required super.toolName,
    required this.content,
    super.contribution,
    super.elapsedMs,
  }) : images = const [];

  @MappableConstructor()
  ToolCallSucceeded.withImages({
    required super.callId,
    required super.toolName,
    required this.content,
    List<ImageRef> images = const [],
    super.contribution,
    super.elapsedMs,
  }) : images = List.unmodifiable(images);

  final String content;
  final List<ImageRef> images;
}

/// The call was answered, while its job continues independently.
@MappableClass(discriminatorValue: 'background')
final class ToolCallInBackground extends ToolCallSucceeded
    with ToolCallInBackgroundMappable {
  const ToolCallInBackground({
    required super.callId,
    required super.toolName,
    required super.content,
    super.contribution,
    super.elapsedMs,
  });
}

@MappableClass(discriminatorValue: 'error')
final class ToolCallFailed extends ToolCallResponse
    with ToolCallFailedMappable {
  const ToolCallFailed({
    required super.callId,
    required super.toolName,
    required this.message,
    this.content = '',
    super.contribution,
    super.elapsedMs,
  });

  final String message;
  final String content;
}

@MappableClass(discriminatorValue: 'canceled')
final class ToolCallCanceled extends ToolCallResponse
    with ToolCallCanceledMappable {
  const ToolCallCanceled({
    required super.callId,
    required super.toolName,
    required this.message,
    super.elapsedMs,
  });

  final String message;
}
