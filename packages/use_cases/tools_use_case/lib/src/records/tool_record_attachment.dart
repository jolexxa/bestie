import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';

part 'tool_record_attachment.mapper.dart';

/// What a tool call has to show of the text it left on disk: the text, a
/// record being read, or nothing — the answers to one question, on one
/// stream.
@model
@MappableClass()
sealed class ToolRecordAttachment with ToolRecordAttachmentMappable {
  const ToolRecordAttachment();
}

/// The record is in memory, ready to draw.
@model
@MappableClass()
final class ToolRecordReady extends ToolRecordAttachment
    with ToolRecordReadyMappable {
  const ToolRecordReady(this.text);

  final String text;
}

/// The call left a record, and it is being read — draw the chrome now, the
/// contents follow.
@model
@MappableClass()
final class ToolRecordReading extends ToolRecordAttachment
    with ToolRecordReadingMappable {
  const ToolRecordReading({required this.bytes});

  /// How much of a record is on its way, as it sits on disk.
  final int bytes;
}

/// The call left no text record.
@model
@MappableClass()
final class ToolRecordNone extends ToolRecordAttachment
    with ToolRecordNoneMappable {
  const ToolRecordNone();
}
