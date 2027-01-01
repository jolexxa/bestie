import 'package:prompt_content_protocol/prompt_content_protocol.dart';
import 'package:tool_protocol/src/models/image_result.dart';
import 'package:tool_protocol/src/models/job_report.dart';
import 'package:tool_protocol/src/models/job_running_in_background.dart';
import 'package:tool_protocol/src/models/tool_call_identity.dart';
import 'package:tool_protocol/src/models/tool_calls_abandoned.dart';
import 'package:tool_protocol/src/tool_call_request.dart';

/// The side that makes tool calls and takes back what became of them.
abstract interface class ToolRequester {
  Stream<ToolCallRequest> get toolRequests;

  /// Calls whose work is no longer wanted; their jobs stop and their reports
  /// go unread.
  Stream<ToolCallsAbandoned> get abandonedCalls;

  /// Reserves this exact request before waiting for dispatch permission.
  ToolRegistration? claim(ToolCallRequest request);

  /// A call has been answered but its work goes on.
  void noteRunningInBackground(JobRunningInBackground job);

  /// Removes an ended process from the live inventory before output is filed.
  void jobEnded(ToolCallIdentity identity);

  Future<AcceptImageResult> acceptImage(
    ToolCallRequest request,
    PromptImage image,
  );

  Future<JobAcknowledgement> deliverReport(JobReport report);
}

/// Wait at dispatch barriers and check the exact invocation before committing.
abstract interface class ToolDispatch {
  Future<void> get resumed;
  bool get current;
}

/// Authority to launch a single invocation and retain it through local drain.
abstract interface class ToolRegistration implements ToolDispatch {
  void release();
}

sealed class JobAcknowledgement {
  const JobAcknowledgement();

  bool get complete => switch (this) {
    JobRecorded() || JobDisplaced() => true,
    JobSaveFailed() => false,
  };
}

/// The outcome has a durable receipt.
final class JobRecorded extends JobAcknowledgement {
  const JobRecorded();
}

/// A displaced or unregistered invocation cannot publish into this selection.
final class JobDisplaced extends JobAcknowledgement {
  const JobDisplaced();
}

/// The same report must be retried without dispatching work again.
final class JobSaveFailed extends JobAcknowledgement {
  const JobSaveFailed();
}
