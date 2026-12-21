import 'package:agents_use_case/src/agents_use_case.dart';
import 'package:fs_tools/fs_tools.dart';
import 'package:intentions/intentions.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tool_worker_pool/tool_worker_pool.dart';

@PartOf(AgentsUseCase)
final class ImageCommandHandler {
  const ImageCommandHandler(this._files);
  final FsTools _files;

  Future<JobOutcome> call(
    ToolWorkRequest work,
    Future<void> cancelled, {
    void Function(JobProgress)? report,
  }) => _files.readImage(
    work.invocation.arguments['path']! as String,
    sandbox: work.sandbox,
    cancelled: cancelled,
    onProgress: report == null
        ? null
        : (bytes, total) => report(
            JobProgress('Reading image', completed: bytes, total: total),
          ),
  );
}
