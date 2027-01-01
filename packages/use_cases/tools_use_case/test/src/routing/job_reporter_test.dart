import 'dart:async';

import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tools_use_case/src/records/tool_record_index.dart';
import 'package:tools_use_case/src/routing/job_manager.dart';
import 'package:tools_use_case/src/routing/job_reporter.dart';

class _Records extends Mock implements ToolRecordIndex {}

class _Registration extends Mock implements ToolRegistration {}

class _MockToolRequester extends Mock implements ToolRequester {}

const _call = ToolCallDefault(id: 'call-1', name: 'search', arguments: {});

void main() {
  setUpAll(
    () => registerFallbackValue(
      const JobReport(
        identity: ToolCallIdentity(
          conversationId: 'conversation',
          agentId: 'agent',
          responseId: 'r',
          callId: 'call',
        ),
        toolName: 'search',
        arguments: <String, Object?>{},
        outcome: JobSucceeded('done'),
      ),
    ),
  );

  setUpAll(
    () => registerFallbackValue(
      const JobRunningInBackground(
        identity: ToolCallIdentity(
          conversationId: 'conversation',
          agentId: 'agent',
          responseId: 'r',
          callId: 'call',
        ),
        toolName: 'search',
      ),
    ),
  );

  late _MockToolRequester requester;

  setUp(() {
    requester = _MockToolRequester();
    when(
      () => requester.deliverReport(any()),
    ).thenAnswer((_) async => const JobRecorded());
  });

  /// Every report delivered so far, in the order they arrived.
  List<JobReport> delivered() => verify(
    () => requester.deliverReport(captureAny()),
  ).captured.cast<JobReport>();

  /// Every job announced as backgrounded, in the order they were taken up.
  List<JobRunningInBackground> announced() => verify(
    () => requester.noteRunningInBackground(captureAny()),
  ).captured.cast<JobRunningInBackground>();

  test('announces a job the moment it is taken up', () async {
    final reporter = JobReporter(requester: requester, records: _Records());
    addTearDown(reporter.dispose);

    reporter.watch(_entry(_call, _DeferredJob()));

    final job = announced().single;
    expect(job.callId, 'call-1');
    expect(job.toolName, 'search');
    expect(job.agentId, 'agent');
    // Announced before anything settles: the row exists while the work does.
    verifyNever(() => requester.deliverReport(any()));
  });

  test('announces each job once, in the order they were taken up', () async {
    final reporter = JobReporter(requester: requester, records: _Records());
    addTearDown(reporter.dispose);

    reporter
      ..watch(_entry(_call, _DeferredJob()))
      ..watch(
        _entry(
          const ToolCallDefault(id: 'call-2', name: 'read', arguments: {}),
          _DeferredJob(),
        ),
      );

    expect(announced().map((j) => j.callId), ['call-1', 'call-2']);
  });

  test('announces the job labeled as its row reads', () async {
    final reporter = JobReporter(requester: requester, records: _Records());
    addTearDown(reporter.dispose);

    reporter.watch(
      _entry(
        const ToolCallDefault(
          id: 'call-1',
          name: 'bash',
          arguments: {'command': 'sleep 30'},
        ),
        _DeferredJob(),
      ),
    );

    final job = announced().single;
    expect(job.labelTemplate, 'Searching');
    expect(job.labelArguments, isEmpty);
  });

  test('tracks equal call ids independently for different agents', () async {
    final manager = JobManager();
    addTearDown(manager.dispose);
    final first = _DeferredJob();
    final second = _DeferredJob();

    manager
      ..add(_entry(_call, first, agentId: 'agent-a'))
      ..add(_entry(_call, second, agentId: 'agent-b'));

    expect(manager.entries, hasLength(2));
    first.complete(const JobSucceeded('first'));
    await Future<void>.delayed(Duration.zero);
    expect(manager.entries.single.agentId, 'agent-b');
  });

  test(
    'reports a settled background job with remaining work for its agent',
    () async {
      final reporter = JobReporter(requester: requester, records: _Records());
      addTearDown(reporter.dispose);
      final first = _DeferredJob();
      final second = _DeferredJob();
      reporter
        ..watch(_entry(_call, first))
        ..watch(
          _entry(
            const ToolCallDefault(id: 'call-2', name: 'read', arguments: {}),
            second,
          ),
        );

      first.complete(const JobSucceeded('done'));
      await Future<void>.delayed(Duration.zero);

      final report = delivered().single;
      expect(report.callId, 'call-1');
      expect(reporter.held.value[report.agentId]!.single.call.id, 'call-2');
      expect(report.outcome, isA<JobSucceeded>());
    },
  );

  test('reports a canceled job so its waiter is told', () async {
    final reporter = JobReporter(requester: requester, records: _Records());
    addTearDown(reporter.dispose);
    final job = _DeferredJob();

    reporter.watch(_entry(_call, job));
    job.complete(const JobCanceled('stopped'));
    await Future<void>.delayed(Duration.zero);

    final report = delivered().single;
    expect(report.callId, 'call-1');
    expect(report.outcome, isA<JobCanceled>());
  });

  test('holds each background job under its agent until it settles', () async {
    final reporter = JobReporter(requester: requester, records: _Records());
    addTearDown(reporter.dispose);
    final first = _DeferredJob();
    final second = _DeferredJob();
    final seen = <Map<String, List<JobEntry>>>[];
    final subscription = reporter.held.listen(seen.add);
    addTearDown(subscription.cancel);

    reporter
      ..watch(_entry(_call, first, agentId: 'agent-a'))
      ..watch(_entry(_call, second, agentId: 'agent-b'));
    await Future<void>.delayed(Duration.zero);

    expect(reporter.held.value.keys, ['agent-a', 'agent-b']);
    expect(reporter.held.value['agent-a']!.single.job, same(first));

    first.complete(const JobSucceeded('done'));
    await Future<void>.delayed(Duration.zero);

    expect(reporter.held.value.keys, ['agent-b']);
    expect(seen.map((held) => held.length), [0, 1, 2, 1]);
  });

  test('live inventory clears before an outstanding receipt drains', () async {
    final reporter = JobReporter(requester: requester, records: _Records());
    final job = _DeferredJob();
    final receipt = Completer<JobAcknowledgement>();
    when(
      () => requester.deliverReport(any()),
    ).thenAnswer((_) => receipt.future);
    final entry = _entry(_call, job);
    reporter.watch(entry);
    job.complete(const JobSucceeded('done'));
    await pumpEventQueue();

    expect(reporter.held.value, isEmpty);
    expect(reporter.outstanding, {entry.identity});
    var done = false;
    final draining = reporter.drain().then((_) => done = true);
    await pumpEventQueue();
    expect(done, isFalse);
    receipt.complete(const JobRecorded());
    await draining;
    expect(reporter.outstanding, isEmpty);
    expect(delivered(), hasLength(1));
    await reporter.dispose();
  });

  test('retries the exact receipt after a write failure', () async {
    final reporter = JobReporter(requester: requester, records: _Records());
    addTearDown(reporter.dispose);
    final job = _DeferredJob();
    final entry = _entry(_call, job);
    when(
      () => requester.deliverReport(any()),
    ).thenAnswer((_) async => const JobSaveFailed());
    reporter.watch(entry);
    job.complete(const JobSucceeded('done'));
    await pumpEventQueue();
    expect(reporter.outstanding, {entry.identity});

    when(
      () => requester.deliverReport(any()),
    ).thenAnswer((_) async => const JobRecorded());
    await reporter.drain();
    final reports = delivered();
    expect(reports, hasLength(2));
    expect(reports.last, same(reports.first));
    expect(reporter.outstanding, isEmpty);
  });
}

JobEntry _entry(ToolCall call, Job job, {String agentId = 'agent'}) => JobEntry(
  call: call,
  definition: _definition,
  identity: ToolCallIdentity(
    conversationId: 'conversation',
    agentId: agentId,
    responseId: 'r',
    callId: call.id,
  ),
  job: job,
  registration: _Registration(),
);

const _definition = ToolDefinition(
  name: 'search',
  description: 'Searches.',
  parameters: {},
  onProgress: 'Searching',
  onSuccess: 'Searched',
  onError: 'Search failed',
);

final class _DeferredJob implements Job {
  final _settled = Completer<JobOutcome>();

  @override
  JobOutcome? get outcome => _settled.isCompleted ? _outcome : null;
  JobOutcome? _outcome;

  @override
  Future<String> get inBackground => Completer<String>().future;

  @override
  Future<JobOutcome> get settled => _settled.future;

  void complete(JobOutcome outcome) {
    _outcome = outcome;
    _settled.complete(outcome);
  }

  @override
  void stop() {}
}
