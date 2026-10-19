import 'package:dart_mappable/dart_mappable.dart';
import 'package:tool_protocol/src/models/label_template.dart';
import 'package:tool_protocol/src/models/tool_definition.dart';

part 'job_running_in_background.mapper.dart';

/// A job whose call has answered while its work carries on, addressed to the
/// agent that started it and labeled as its row reads.
@MappableClass()
final class JobRunningInBackground with JobRunningInBackgroundMappable {
  const JobRunningInBackground({
    required this.conversationId,
    required this.agentId,
    required this.callId,
    required this.toolName,
    this.labelTemplate = '',
    this.labelArguments = const {},
  });

  /// Stamps the job with the label [definition] gives work in progress.
  /// Stamping denormalizes the label onto the job, so its row still reads
  /// correctly after the tool's templates change or the tool is removed.
  factory JobRunningInBackground.stamped({
    required String conversationId,
    required String agentId,
    required String callId,
    required String toolName,
    required Map<String, Object?> arguments,
    ToolDefinition? definition,
  }) {
    final template = switch (definition) {
      null => '',
      ToolDefinition(:final onRunningInBackground)
          when onRunningInBackground.isNotEmpty =>
        onRunningInBackground,
      final defined => defined.onProgress,
    };
    return JobRunningInBackground(
      conversationId: conversationId,
      agentId: agentId,
      callId: callId,
      toolName: toolName,
      labelTemplate: template,
      labelArguments: labelArgumentsFor(template, arguments),
    );
  }

  final String conversationId;
  final String agentId;
  final String callId;
  final String toolName;

  /// Label template for this job, or empty when its tool declares none.
  final String labelTemplate;

  /// Only the arguments [labelTemplate] substitutes.
  final Map<String, Object?> labelArguments;

  /// The job's label as plain text; the tool's name without a template.
  String get labelText => labelTemplate.isEmpty
      ? toolName
      : renderLabel(labelTemplate, labelArguments);
}
