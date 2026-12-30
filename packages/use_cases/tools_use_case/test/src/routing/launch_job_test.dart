import 'dart:async';

import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tools_use_case/src/routing/gpu_queue.dart';
import 'package:tools_use_case/src/routing/launch_job.dart';

class _Plan extends Mock implements PreparedInvocation {}

class _Queue extends Mock implements GpuScheduler {}

void main() {
  test('approval and generation both precede exclusive reservation', () async {
    final plan = _Plan();
    final queue = _Queue();
    final decision = Completer<JobFailed?>();
    final generation = Completer<void>();
    when(plan.authorize).thenAnswer((_) => decision.future);
    when(() => queue.submit(plan.launch)).thenReturn(Job.done('ok'));
    final job = LaunchJob(plan);
    final pending = job.start(
      exclusive: true,
      generation: generation.future,
      gpu: queue,
    );
    verifyNever(() => queue.submit(plan.launch));
    decision.complete(null);
    await pumpEventQueue();
    verifyNever(() => queue.submit(plan.launch));
    generation.complete();
    await pending;
    verify(() => queue.submit(plan.launch)).called(1);
  });

  test('stop while waiting for permission prevents launch', () async {
    final decision = Completer<JobFailed?>();
    final plan = _Plan();
    when(plan.authorize).thenAnswer((_) => decision.future);
    final job = LaunchJob(plan);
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
    final job = LaunchJob(plan);
    await job.start(exclusive: true);
    expect(await job.settled, same(denied));
    verifyNever(plan.launch);
  });
}
