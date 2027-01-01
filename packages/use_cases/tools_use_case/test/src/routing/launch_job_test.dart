import 'dart:async';

import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tools_use_case/src/routing/gpu_queue.dart';
import 'package:tools_use_case/src/routing/launch_job.dart';

class _Plan extends Mock implements PreparedInvocation {}

class _Queue extends Mock implements GpuScheduler {}

class _Child extends Mock implements Job {}

class _Registration extends Mock implements ToolRegistration {}

void main() {
  const identity = ToolCallIdentity(
    conversationId: 'test',
    agentId: 'p',
    responseId: 'r',
    callId: '1',
  );
  final grant = _Registration();
  when(() => grant.current).thenReturn(true);
  when(() => grant.resumed).thenAnswer((_) async {});

  test('reports handoff and settles only when the child settles', () async {
    final plan = _Plan();
    final child = _Child();
    final end = Completer<JobOutcome>();
    when(plan.authorize).thenAnswer((_) async => null);
    when(plan.launch).thenAnswer((_) async => child);
    when(() => child.inBackground).thenAnswer((_) async => 'running');
    when(() => child.settled).thenAnswer((_) => end.future);
    final job = LaunchJob(plan, identity: identity, registration: grant);
    final pending = job.start(exclusive: false);
    expect(await job.inBackground, 'running');
    expect(job.outcome, isNull);
    job.stop();
    verify(child.stop).called(1);
    end.complete(const JobCanceled('stopped'));
    await pending;
    expect(await job.settled, isA<JobCanceled>());
  });

  test('waits for checkout and rejects a displaced reservation', () async {
    final gate = Completer<void>();
    final plan = _Plan();
    final registration = _Registration();
    when(() => registration.resumed).thenAnswer((_) => gate.future);
    when(() => registration.current).thenReturn(false);
    final job = LaunchJob(plan, identity: identity, registration: registration);
    final pending = job.start(exclusive: false);
    expect(job.outcome, isNull);
    gate.complete();
    await pending;
    expect(await job.settled, isA<JobCanceled>());
    verifyNever(plan.authorize);
    verifyNever(plan.launch);
  });

  test('rechecks the reservation after authorization', () async {
    final plan = _Plan();
    final registration = _Registration();
    when(() => registration.resumed).thenAnswer((_) async {});
    when(() => registration.current).thenReturn(true);
    when(plan.authorize).thenAnswer((_) async {
      when(() => registration.current).thenReturn(false);
      return null;
    });
    final job = LaunchJob(plan, identity: identity, registration: registration);
    await job.start(exclusive: false);
    expect(await job.settled, isA<JobFailed>());
    verifyNever(plan.launch);
  });

  test('refuses an exclusive launch with no scheduler', () async {
    final plan = _Plan();
    when(plan.authorize).thenAnswer((_) async => null);
    final job = LaunchJob(plan, identity: identity, registration: grant);
    await job.start(exclusive: true);
    expect(await job.settled, isA<JobFailed>());
    verifyNever(plan.launch);
  });

  for (final before in [true, false]) {
    test(
      'separates preparation failure from lost launch (before $before)',
      () async {
        final plan = _Plan();
        when(plan.authorize).thenAnswer((_) async {
          if (before) throw StateError('authorization');
          return null;
        });
        when(plan.launch).thenThrow(StateError('lost'));
        final job = LaunchJob(plan, identity: identity, registration: grant);
        await job.start(exclusive: false);
        expect(
          await job.settled,
          before ? isA<JobFailed>() : isA<JobReleaseUnknown>(),
        );
      },
    );
  }

  test('approval and generation both precede exclusive reservation', () async {
    final plan = _Plan();
    final queue = _Queue();
    final decision = Completer<JobFailed?>();
    final generation = Completer<void>();
    when(plan.authorize).thenAnswer((_) => decision.future);
    final job = LaunchJob(plan, identity: identity, registration: grant);
    when(() => queue.submit(job)).thenReturn(Job.done('ok'));
    final pending = job.start(
      exclusive: true,
      generation: generation.future,
      gpu: queue,
    );
    verifyNever(() => queue.submit(job));
    decision.complete(null);
    await pumpEventQueue();
    verifyNever(() => queue.submit(job));
    generation.complete();
    await pending;
    verify(() => queue.submit(job)).called(1);
  });

  test('stop while waiting for permission prevents launch', () async {
    final decision = Completer<JobFailed?>();
    final plan = _Plan();
    when(plan.authorize).thenAnswer((_) => decision.future);
    final job = LaunchJob(plan, identity: identity, registration: grant);
    final done = job.start(exclusive: false);
    job.stop();
    expect(await job.settled, isA<JobCanceled>());
    decision.complete(null);
    await done;
    verify(plan.cancel).called(1);
    verifyNever(plan.launch);
  });
  test('a denied exclusive call never needs GPU access', () async {
    final plan = _Plan();
    const denied = JobFailed('no');
    when(plan.authorize).thenAnswer((_) async => denied);
    final job = LaunchJob(plan, identity: identity, registration: grant);
    await job.start(exclusive: true);
    expect(await job.settled, same(denied));
    verifyNever(plan.launch);
  });
}
