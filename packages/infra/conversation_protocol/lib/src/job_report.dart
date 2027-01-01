import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';
import 'package:tool_protocol/tool_protocol.dart';

part 'job_report.mapper.dart';

@model
enum DeliveredJobStatus {
  succeeded('success'),
  failed('failure'),
  cancelled('cancelled'),
  unknown('unknown');

  const DeliveredJobStatus(this.label);
  final String label;
}

/// Persistable projection of a router-produced [JobReport].
@model
@MappableClass()
final class DeliveredJobReport with DeliveredJobReportMappable {
  const DeliveredJobReport({
    required this.identity,
    required this.toolName,
    required bool succeeded,
    required this.body,
    this.readableBytes,
    bool cancelled = false,
    bool unknown = false,
    this.contribution,
    this.labelTemplate = '',
    this.labelArguments = const {},
  }) : status = unknown
           ? DeliveredJobStatus.unknown
           : cancelled
           ? DeliveredJobStatus.cancelled
           : succeeded
           ? DeliveredJobStatus.succeeded
           : DeliveredJobStatus.failed;

  /// Stamps [report] with the label [definition] gives a settled job, keeping
  /// only the arguments that label substitutes. Stamping denormalizes the
  /// label onto the transcript, so the row still reads correctly after the
  /// originating call is compacted away or the tool's templates change.
  factory DeliveredJobReport.fromJobReport(
    JobReport report, {
    ToolDefinition? definition,
  }) {
    final succeeded = report.outcome is JobSucceeded;
    final template = switch (definition) {
      null => '',
      final d => succeeded ? d.onJobSuccess : d.onJobError,
    };
    return DeliveredJobReport(
      identity: report.identity,
      toolName: report.toolName,
      succeeded: succeeded,
      cancelled: report.outcome is JobCanceled,
      unknown: report.outcome is JobReleaseUnknown,
      body: switch (report.outcome) {
        JobSucceeded(:final content) => content,

        JobFailed(:final message, :final content) =>
          content.isEmpty ? message : '$message\n\n$content',
      },
      contribution: report.outcome.contribution,
      readableBytes: report.readableBytes,
      labelTemplate: template,
      labelArguments: labelArgumentsFor(template, report.arguments),
    );
  }

  final ToolCallIdentity identity;
  String get callId => identity.callId;
  final String toolName;
  final DeliveredJobStatus status;

  /// Preserve the journal fields used by older clients.
  bool get succeeded => status == DeliveredJobStatus.succeeded;
  bool get cancelled => status == DeliveredJobStatus.cancelled;
  bool get unknown => status == DeliveredJobStatus.unknown;

  /// A verified outcome may replace uncertainty for this exact handoff once.
  bool resolves(DeliveredJobReport previous) =>
      previous.unknown &&
      !unknown &&
      identity == previous.identity &&
      toolName == previous.toolName;

  final String body;

  /// What the job produced besides [body], shown to the user only.
  final Contribution? contribution;

  final int? readableBytes;

  /// Label template for this report, or empty when its tool declares none.
  final String labelTemplate;

  /// Only the arguments [labelTemplate] substitutes.
  final Map<String, Object?> labelArguments;
}

const jobReportPreamble = '<!-- Automated job report, not from the user. -->';

/// Renders a coalesced delivery batch as one unsolicited user message.
String composeJobReportText(List<DeliveredJobReport> reports) {
  final buffer = StringBuffer(jobReportPreamble);
  for (final report in reports) {
    buffer
      ..write('\n\n<job id="${report.callId}" tool="${report.toolName}" ')
      ..write('status="${report.status.label}">\n')
      ..write(report.body)
      ..write('\n</job>');
  }
  return buffer.toString();
}
