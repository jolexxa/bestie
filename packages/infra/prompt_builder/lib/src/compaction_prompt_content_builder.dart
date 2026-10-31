import 'package:prompt_builder/src/compaction_prompt_content.dart';
import 'package:prompt_builder/src/running_subagent.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// Supplies the compaction summarizer's prompt content.
abstract interface class CompactionPromptContentBuilder {
  /// Content for a compaction with [runningJobs] and [runningSubagents] in
  /// progress.
  CompactionPromptContent build({
    required List<JobRunningInBackground> runningJobs,
    required List<RunningSubagent> runningSubagents,
  });
}
