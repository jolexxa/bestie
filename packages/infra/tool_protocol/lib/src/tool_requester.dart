import 'package:prompt_content_protocol/prompt_content_protocol.dart';
import 'package:tool_protocol/src/models/image_result.dart';
import 'package:tool_protocol/src/models/job_report.dart';
import 'package:tool_protocol/src/models/job_running_in_background.dart';
import 'package:tool_protocol/src/models/tool_calls_abandoned.dart';
import 'package:tool_protocol/src/tool_call_request.dart';

/// The side that makes tool calls and takes back what became of them.
abstract interface class ToolRequester {
  Stream<ToolCallRequest> get toolRequests;

  /// Calls whose work is no longer wanted; their jobs stop and their reports
  /// go unread.
  Stream<ToolCallsAbandoned> get abandonedCalls;

  /// A call has been answered but its work goes on.
  void noteRunningInBackground(JobRunningInBackground job);

  Future<AcceptImageResult> acceptImage(
    ToolCallRequest request,
    PromptImage image,
  );

  void deliverReport(JobReport report);
}
