import 'package:conversation_protocol/src/conversation_entry.dart';
import 'package:conversation_protocol/src/job_report.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// Which background jobs have reported back, and which are still running.
extension RunningJobs on Iterable<ConversationEntry> {
  /// Reports delivered so far, by the call each settles.
  Map<ToolCallIdentity, DeliveredJobReport> get reportsByCall => {
    for (final entry in whereType<JobReportEntry>())
      for (final report in entry.reports) report.identity: report,
  };

  /// Jobs noted as running whose report has not arrived.
  List<JobRunningInBackground> get runningJobs {
    final reported = reportsByCall;
    return [
      for (final entry in whereType<JobRunningInBackgroundEntry>())
        if (!reported.containsKey(entry.job.identity)) entry.job,
    ];
  }
}
