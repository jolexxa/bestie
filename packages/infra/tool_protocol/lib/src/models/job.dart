import 'dart:async';

import 'package:prompt_content_protocol/prompt_content_protocol.dart';
import 'package:tool_protocol/src/models/contribution.dart';

/// Work started by one tool call. A call may finish before its job does.
abstract interface class Job {
  factory Job.done(String content, {Contribution? contribution}) =
      _CompletedJob.succeeded;

  factory Job.failed(
    String message, {
    String content,
    Contribution? contribution,
  }) = _CompletedJob.failed;

  /// Asks the feature to stop this work. It is always fire-and-forget.
  void stop();

  /// Null until the job has settled.
  JobOutcome? get outcome;

  /// The job's one eventual outcome.
  Future<JobOutcome> get settled;

  /// Completes only when the feature hands the call back while work continues.
  Future<String> get inBackground;
}

/// Holds a bounded result slot until the caller finishes consuming the outcome.
abstract interface class StagedJob implements Job {
  void release();
}

/// A foreground job may publish measured progress until it answers.
abstract interface class ProgressJob implements Job {
  Stream<JobProgress> get progress;
}

final class JobProgress {
  const JobProgress(this.label, {this.completed = 0, this.total});
  final String label;
  final int completed;
  final int? total;

  double? get fraction => switch (total) {
    final count? when count > 0 && completed >= 0 && completed <= count =>
      completed / count,
    _ => null,
  };
}

/// The terminal outcome of a [Job].
sealed class JobOutcome {
  const JobOutcome({this.contribution});

  /// What the work produced besides its answer, however it ended.
  final Contribution? contribution;
}

/// Work completed successfully.
base class JobSucceeded extends JobOutcome {
  const JobSucceeded(this.content, {super.contribution});

  final String content;
}

/// A foreground answer awaiting storage in its owning conversation.
final class ImageJobSucceeded extends JobSucceeded {
  const ImageJobSucceeded(super.content, this.image);

  final PromptImage image;
}

/// Work failed, optionally after producing output.
base class JobFailed extends JobOutcome {
  const JobFailed(this.message, {this.content = '', super.contribution});

  final String message;
  final String content;
}

/// The outcome needs verification even when another owner holds the resource.
base class JobOutcomeUnknown extends JobFailed {
  const JobOutcomeUnknown(super.message);
}

/// The local responder still owes confirmation of resource release.
final class JobReleaseUnknown extends JobOutcomeUnknown {
  const JobReleaseUnknown(super.message);
}

/// Work was deliberately stopped.
base class JobCanceled extends JobFailed {
  const JobCanceled(super.message, {super.content, super.contribution});
}

final class _CompletedJob implements Job {
  _CompletedJob.succeeded(String content, {Contribution? contribution})
    : _outcome = JobSucceeded(content, contribution: contribution);

  _CompletedJob.failed(
    String message, {
    String content = '',
    Contribution? contribution,
  }) : _outcome = JobFailed(
         message,
         content: content,
         contribution: contribution,
       );

  final JobOutcome _outcome;

  @override
  JobOutcome get outcome => _outcome;

  @override
  Future<JobOutcome> get settled => Future.value(_outcome);

  @override
  Future<String> get inBackground => Completer<String>().future;

  @override
  void stop() {}
}
