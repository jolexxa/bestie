import 'package:prompt_builder/src/compaction_prompt_content.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// Supplies the compaction summarizer's prompt content.
abstract interface class CompactionPromptContentBuilder {
  /// Content for a compaction with [runningJobs] in progress.
  CompactionPromptContent build({
    required List<JobRunningInBackground> runningJobs,
  });
}
