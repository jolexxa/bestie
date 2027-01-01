import 'dart:async';
import 'dart:typed_data';

import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart'
    show SystemInfoSnapshot;
import 'package:built_in_server_repository/built_in_server_repository.dart';
import 'package:clock/clock.dart';
import 'package:mocktail/mocktail.dart';
import 'package:platform_repository/platform_repository.dart';
import 'package:prompt_content_protocol/prompt_content_protocol.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tools_use_case/src/records/tool_record_index.dart';
import 'package:tools_use_case/src/routing/gpu_queue.dart';
import 'package:tools_use_case/src/routing/job_drain.dart';
import 'package:tools_use_case/src/routing/job_manager.dart';
import 'package:tools_use_case/src/routing/tool_router.dart';

const _definition = ToolDefinition(
  name: 'search',
  description: 'Searches.',
  parameters: {},
  onProgress: 'Searching',
  onSuccess: 'Searched',
  onError: 'Search failed',
);

final _frozen = Clock.fixed(DateTime.utc(2026, 1, 2));

class _Preparing extends Mock implements PreparingResponder {}

class _Plan extends Mock implements PreparedInvocation {}

class _Progress extends Mock implements ProgressJob, StagedJob {}

class _Launch extends Mock implements GpuLaunch {}

class _Server extends Mock implements BuiltInServerRepository {}

class _Platform extends Mock implements OSPlatformRepository {}

final class _Exclusive extends _Responder implements GpuToolResponder {
  _Exclusive(super._respond);
  @override
  bool requiresGpu(ToolCallInvocation invocation) => true;
}

class _Registration extends Mock implements ToolRegistration {}

void main() {
  registerFallbackValue(_Registration());
  setUpAll(() => registerFallbackValue(_request()));

  group('exclusive GPU calls', () {
    late _Server server;
    late _Platform platform;
    late GpuQueue queue;
    const held = GpuAcquired(1, evicted: true);
    Job submit(Future<Job> Function() launch) {
      final work = _Launch();
      when(() => work.identity).thenReturn(_request().identity);
      when(work.launch).thenAnswer((_) => launch());
      return queue.submit(work);
    }

    setUpAll(() => registerFallbackValue(_request().identity));

    setUp(() {
      server = _Server();
      platform = _Platform();
      when(platform.readSystemInfo).thenReturn(
        const SystemInfoSnapshot(
          logicalCoreCount: 1,
          totalRamBytes: 100,
          availableRamBytes: 75,
          platformAlwaysUnified: false,
        ),
      );
      when(
        () => server.reserveGpu(maxSnapshotBytes: 60),
      ).thenAnswer((_) async => held);
      when(
        () => server.returnGpu(held),
      ).thenAnswer((_) async => const GpuReleased());
      when(() => server.bindGpuCall(held, any())).thenAnswer((_) async => true);
      when(
        () => server.releaseGpuCall(held, any()),
      ).thenAnswer((_) async => true);
      queue = GpuQueue(server, platform);
    });
    tearDown(() => queue.close());

    test(
      'waits for the last call before dispatch and amortizes eviction',
      () async {
        final requests = StreamController<ToolCallRequest>();
        final generation = Completer<void>();
        final first = _DeferredJob();
        final starts = <String>[];
        final router = ToolRouter(
          gpu: queue,
          requester: _requesterFor(requests),
          records: _MockToolRecordIndex(),
          responders: {
            'search': _Exclusive((i) async {
              starts.add(i.callId);
              return i.callId == 'a' ? first : Job.done('done');
            }),
          },
        );
        final a = _request(id: 'a', barrier: generation.future);
        final b = _request(id: 'b', barrier: generation.future);
        requests
          ..add(a)
          ..add(b);
        await pumpEventQueue();
        verifyNever(platform.readSystemInfo);
        expect(router.entries.map((entry) => entry.identity), [
          a.identity,
          b.identity,
        ]);
        generation.complete();
        await pumpEventQueue();
        expect(starts, ['a']);
        verifyNever(() => server.returnGpu(held));
        first.complete(const JobSucceeded('first'));
        expect(await a.response, isA<ToolCallSucceeded>());
        expect(await b.response, isA<ToolCallSucceeded>());
        expect(starts, ['a', 'b']);
        verifyInOrder([
          () => server.bindGpuCall(held, a.identity),
          () => server.releaseGpuCall(held, a.identity),
          () => server.bindGpuCall(held, b.identity),
          () => server.releaseGpuCall(held, b.identity),
        ]);
        verify(() => server.reserveGpu(maxSnapshotBytes: 60)).called(1);
        verify(() => server.returnGpu(held)).called(1);
        await router.dispose();
        await requests.close();
      },
    );
    test('refuses an exclusive responder without a queue', () async {
      final requests = StreamController<ToolCallRequest>();
      final router = ToolRouter(
        requester: _requesterFor(requests),
        records: _MockToolRecordIndex(),
        responders: {'search': _Exclusive((_) async => fail('started'))},
      );
      final request = _request();
      requests.add(request);
      expect(await request.response, isA<ToolCallFailed>());
      await router.dispose();
      await requests.close();
    });

    test('a durable GPU hold survives local drain', () async {
      when(
        () => server.returnGpu(held, confirmed: false),
      ).thenAnswer((_) async => const GpuReleaseFailed('unknown'));
      final requests = StreamController<ToolCallRequest>();
      final lost = _DeferredJob()..complete(const JobReleaseUnknown('lost'));
      final router = ToolRouter(
        gpu: queue,
        requester: _requesterFor(requests),
        records: _MockToolRecordIndex(),
        responders: {'search': _Exclusive((_) async => lost)},
      );
      final request = _request();
      requests.add(request);
      expect(
        (await request.response as ToolCallFailed).message,
        contains('bestie gpu recover'),
      );
      expect(await router.drain(), isA<JobsDrained>());
      verify(() => server.bindGpuCall(held, request.identity)).called(1);
      verifyNever(() => server.releaseGpuCall(held, request.identity));
      verify(() => server.returnGpu(held, confirmed: false)).called(1);
      await router.dispose();
      await requests.close();
    });

    test('untransferred unknown work still blocks shutdown', () async {
      final requests = StreamController<ToolCallRequest>();
      final lost = _DeferredJob()..complete(const JobReleaseUnknown('lost'));
      final router = ToolRouter(
        gpu: queue,
        requester: _requesterFor(requests),
        records: _MockToolRecordIndex(),
        responders: {'search': _Responder((_) async => lost)},
      );
      final request = _request();
      requests.add(request);
      expect(await request.response, isA<ToolCallFailed>());
      expect((await router.drain() as JobsUnresolved).calls, {
        request.identity,
      });
      await router.dispose();
      await requests.close();
    });

    test('cancellation during binding relinquishes the launch', () async {
      final bind = Completer<bool>();
      when(
        () => server.bindGpuCall(held, any()),
      ).thenAnswer((_) => bind.future);
      final job = submit(() async => fail('started'));
      await pumpEventQueue();
      job.stop();
      bind.complete(true);
      expect(await job.settled, isA<JobCanceled>());
      verify(() => server.releaseGpuCall(held, any())).called(1);
    });

    test('does not hand an unconfirmed device to the next caller', () async {
      when(
        () => server.returnGpu(held, confirmed: false),
      ).thenAnswer((_) async => const GpuReleaseFailed('unknown'));
      final lost = _DeferredJob();
      final first = submit(() async => lost);
      final second = submit(() async => fail('started'));
      lost.complete(const JobReleaseUnknown('connection lost'));
      expect(await first.settled, isA<JobFailed>());
      expect(await second.settled, isA<JobFailed>());
      verify(() => server.returnGpu(held, confirmed: false)).called(1);
      verifyNever(() => server.returnGpu(held));
    });
    test(
      'a lost second call preserves the first result in the batch',
      () async {
        when(
          () => server.returnGpu(held, confirmed: false),
        ).thenAnswer((_) async => const GpuReleaseFailed('unknown'));
        final first = submit(() async => Job.done('completed'));
        final second = submit(
          () async => _DeferredJob()..complete(const JobReleaseUnknown('lost')),
        );
        expect((await first.settled as JobSucceeded).content, 'completed');
        final lost = await second.settled;
        expect(lost, isA<JobOutcomeUnknown>());
        expect(lost, isNot(isA<JobReleaseUnknown>()));
        verify(() => server.returnGpu(held, confirmed: false)).called(1);
      },
    );
    test('reports loss of a running job as an uncertain release', () async {
      when(
        () => server.returnGpu(held, confirmed: false),
      ).thenAnswer((_) async => const GpuReleaseFailed('unknown'));
      final job = _Progress();
      when(() => job.settled).thenAnswer((_) async => throw StateError('gone'));
      expect(await submit(() async => job).settled, isA<JobFailed>());
      verify(() => server.returnGpu(held, confirmed: false)).called(1);
    });
    test('holds through cancellation until the process exits', () async {
      final active = _DeferredJob();
      final job = submit(() async => active);
      await pumpEventQueue();
      final skip = submit(() async => fail('started'))..stop();
      job
        ..stop()
        ..stop();
      expect(active.stops, 1);
      verifyNever(() => server.returnGpu(held));
      active.complete(const JobCanceled('stopped'));
      expect(await job.settled, isA<JobCanceled>());
      expect(await skip.settled, isA<JobCanceled>());
      verify(() => server.returnGpu(held)).called(1);
    });
    test('skips stopped work and refuses submissions after close', () async {
      final job = submit(() async => fail('started'))..stop();
      expect(await job.settled, isA<JobCanceled>());
      await queue.close();
      expect(
        submit(() async => fail('closed')).outcome,
        isA<JobFailed>(),
      );
      verifyNever(platform.readSystemInfo);
    });
    test('returns a late grant when closed during reservation', () async {
      final grant = Completer<GpuAccess>();
      when(
        () => server.reserveGpu(maxSnapshotBytes: 60),
      ).thenAnswer((_) => grant.future);
      var started = false;
      final job = submit(() async {
        started = true;
        return Job.done('unexpected');
      });
      await pumpEventQueue();
      verify(() => server.reserveGpu(maxSnapshotBytes: 60)).called(1);
      final closed = queue.close();
      expect(await job.settled, isA<JobFailed>());
      grant.complete(held);
      await closed;
      expect(started, isFalse);
      verify(() => server.returnGpu(held)).called(1);
    });
    test('never launches an unrecorded call', () async {
      when(
        () => server.bindGpuCall(held, any()),
      ).thenAnswer((_) async => false);
      when(
        () => server.returnGpu(held, confirmed: false),
      ).thenAnswer((_) async => const GpuReleaseFailed('unknown'));
      expect(
        await submit(() async => fail('unrecorded')).settled,
        isA<JobFailed>(),
      );
      verifyNever(() => server.releaseGpuCall(held, any()));
    });

    test('a missing release acknowledgement blocks the next call', () async {
      when(
        () => server.releaseGpuCall(held, any()),
      ).thenAnswer((_) async => false);
      when(
        () => server.returnGpu(held, confirmed: false),
      ).thenAnswer((_) async => const GpuReleaseFailed('unknown'));
      final first = submit(() async => Job.done('done'));
      final second = submit(() async => fail('unverified release'));
      expect((await first.settled as JobSucceeded).content, 'done');
      expect(await second.settled, isA<JobFailed>());
      verify(() => server.bindGpuCall(held, any())).called(1);
    });

    test('never starts work without a grant', () async {
      when(
        () => server.reserveGpu(maxSnapshotBytes: 60),
      ).thenAnswer((_) async => const GpuUnavailable('busy'));
      expect(
        await submit(() async => fail('busy')).settled,
        isA<JobFailed>(),
      );
      when(platform.readSystemInfo).thenThrow(StateError('unavailable'));
      expect(
        await submit(() async => fail('no memory')).settled,
        isA<JobFailed>(),
      );
    });
    test(
      'a throwing responder cannot prove the device is free',
      () async {
        when(
          () => server.returnGpu(held, confirmed: false),
        ).thenAnswer((_) async => const GpuReleaseFailed('unknown'));
        expect(
          await submit(() async => throw StateError('oops')).settled,
          isA<JobFailed>(),
        );
        verifyNever(() => server.releaseGpuCall(held, any()));
        verify(() => server.returnGpu(held, confirmed: false)).called(1);
      },
    );
    test('model recovery failure preserves every completed job', () async {
      when(
        () => server.returnGpu(held),
      ).thenAnswer((_) async => const GpuReleaseFailed('oom'));
      final first = submit(() async => Job.done('first'));
      final second = submit(() async => Job.done('second'));
      expect((await first.settled as JobSucceeded).content, 'first');
      expect((await second.settled as JobSucceeded).content, 'second');
      expect(
        await submit(() async => fail('unavailable')).settled,
        isA<JobFailed>(),
      );
    });
  });
  test(
    'forwards live progress and drops calls cancelled during dispatch',
    () async {
      final requests = StreamController<ToolCallRequest>();
      final job = _Progress();
      final progress = StreamController<JobProgress>.broadcast();
      final result = Completer<JobOutcome>();
      when(() => job.progress).thenAnswer((_) => progress.stream);
      when(() => job.settled).thenAnswer((_) => result.future);
      when(
        () => job.inBackground,
      ).thenAnswer((_) => Completer<String>().future);
      final pending = Completer<Job>();
      final router = ToolRouter(
        requester: _requesterFor(requests),
        records: _MockToolRecordIndex(),
        responders: {
          'search': _Responder(
            (call) async => call.callId == 'late' ? pending.future : job,
          ),
        },
      );
      addTearDown(() async {
        await progress.close();
        await requests.close();
        await router.dispose();
      });
      final updates = <JobProgress>[];
      final request = _request();
      final subscription = request.progress.listen(updates.add);
      addTearDown(subscription.cancel);
      requests.add(request);
      await pumpEventQueue();
      progress.add(const JobProgress('reading'));
      await pumpEventQueue();
      result.complete(const JobSucceeded('done'));
      await request.response;
      await pumpEventQueue();
      expect(updates.single.label, 'reading');
      expect(progress.hasListener, isFalse);
      final late = _request(id: 'late');
      requests.add(late);
      await pumpEventQueue();
      late.settle(
        const ToolCallCanceled(
          callId: 'late',
          toolName: 'search',
          message: 'stop',
        ),
      );
      pending.complete(job);
      await pumpEventQueue();
      verify(job.stop).called(1);
      verify(job.release).called(2);
    },
  );
  setUpAll(
    () => registerFallbackValue(
      const JobReport(
        identity: ToolCallIdentity(
          conversationId: 'conversation-1',
          agentId: 'agent-1',
          responseId: 'r',
          callId: 'call-1',
        ),
        toolName: 'search',
        arguments: <String, Object?>{},
        outcome: JobSucceeded('finished'),
      ),
    ),
  );

  test('router cancellation withdraws a pending approval', () async {
    final requests = StreamController<ToolCallRequest>();
    final responder = _Preparing();
    final plan = _Plan();
    registerFallbackValue(
      ToolCallInvocation(
        identity: const ToolCallIdentity(
          conversationId: 'chat',
          agentId: 'a',
          responseId: 'r',
          callId: 'c',
        ),
        toolName: 'search',
        arguments: {},
        maxOutputChars: 1,
        outputPath: 'out',
      ),
    );
    final decision = Completer<JobFailed?>();
    when(() => responder.prepare(any(), any())).thenReturn(plan);
    when(() => responder.requiresGpu(any())).thenReturn(false);
    when(plan.authorize).thenAnswer((_) => decision.future);
    final router = ToolRouter(
      requester: _requesterFor(requests),
      records: _MockToolRecordIndex(),
      responders: {'search': responder},
    );
    final request = _request();
    requests.add(request);
    await _pump();
    verify(plan.authorize).called(1);
    await requests.close();
    await router.dispose();
    decision.complete(null);
    await _pump();
    verify(plan.cancel).called(1);
    verifyNever(plan.launch);
  });

  test('settles a completed job as a terminal success response', () async {
    await withClock(_frozen, () async {
      final requests = StreamController<ToolCallRequest>();
      final router = ToolRouter(
        requester: _requesterFor(requests),
        records: _MockToolRecordIndex(),
        responders: {'search': _Responder((_) async => Job.done('found'))},
      );
      addTearDown(() async {
        await requests.close();
        await router.dispose();
      });
      final request = _request();

      requests.add(request);

      expect(
        await request.response,
        const ToolCallSucceeded(
          callId: 'call-1',
          toolName: 'search',
          content: 'found',
          elapsedMs: 0,
        ),
      );
    });
  });

  for (final handoff in [false, true]) {
    test(
      'cancellation wins over queued job effects (handoff $handoff)',
      () async {
        final requests = StreamController<ToolCallRequest>();
        final records = _MockToolRecordIndex();
        final job = _DeferredJob();
        final router = ToolRouter(
          requester: _requesterFor(requests),
          records: records,
          responders: {'search': _Responder((_) async => job)},
        );
        addTearDown(() async {
          await requests.close();
          await router.dispose();
        });
        final request = _request();
        requests.add(request);
        await _pump();
        if (handoff) {
          job.handoff('waiting');
        } else {
          job.complete(const JobSucceeded('done'));
        }
        expect(
          request.settle(
            const ToolCallCanceled(
              callId: 'call-1',
              toolName: 'search',
              message: 'cancelled',
            ),
          ),
          isTrue,
        );
        await _pump();
        verifyZeroInteractions(records);
        expect(router.held.value, isEmpty);
        if (handoff) expect(job.stops, 1);
      },
    );
  }

  group('image settlement', () {
    const ref = ImageRef(
      digest: 'digest',
      mediaType: 'image/jpeg',
      byteCount: 3,
    );
    for (final result in const <AcceptImageResult>[
      ImageSaved(ref),
      ImageRequestExpired(),
      ImageSaveFailed('disk full'),
    ]) {
      test(
        'settles a foreground response after ${result.runtimeType}',
        () async {
          final requests = StreamController<ToolCallRequest>();
          final requester = _requesterFor(requests);
          final job = _DeferredJob();
          final request = _request();
          final image = PromptImage(Uint8List.fromList([255, 216, 255]));
          final saving = Completer<AcceptImageResult>();
          when(
            () => requester.acceptImage(request, image),
          ).thenAnswer((_) => saving.future);
          final router = ToolRouter(
            requester: requester,
            records: _MockToolRecordIndex(),
            responders: {'search': _Responder((_) async => job)},
          );
          addTearDown(() async {
            await requests.close();
            await router.dispose();
          });
          requests.add(request);
          job.complete(ImageJobSucceeded('read', image));
          await _pump();
          verify(() => requester.acceptImage(request, image)).called(1);
          saving.complete(result);
          final response = await request.response;
          switch (result) {
            case ImageSaved():
              expect((response as ToolCallSucceeded).images, [ref]);
            case ImageRequestExpired():
              expect(response, isA<ToolCallCanceled>());
            case ImageSaveFailed():
              expect((response as ToolCallFailed).message, 'disk full');
          }
        },
      );
    }
  });

  test('tells the record index what each call settled as', () async {
    await withClock(_frozen, () async {
      final requests = StreamController<ToolCallRequest>();
      final records = _MockToolRecordIndex();
      final router = ToolRouter(
        requester: _requesterFor(requests),
        records: records,
        responders: {'search': _Responder((_) async => Job.done('found'))},
      );
      addTearDown(() async {
        await requests.close();
        await router.dispose();
      });
      final request = _request();

      requests.add(request);
      final response = await request.response;

      verify(() => records.settled(request, response)).called(1);
    });
  });

  test(
    'passes the validated arguments unchanged to the responder',
    () async {
      final requests = StreamController<ToolCallRequest>();
      ToolCallInvocation? seen;
      final router = ToolRouter(
        requester: _requesterFor(requests),
        records: _MockToolRecordIndex(),
        responders: {
          'search': _Responder((invocation) async {
            seen = invocation;
            return Job.done('found');
          }),
        },
      );
      addTearDown(() async {
        await requests.close();
        await router.dispose();
      });
      final request = ToolCallRequest(
        const ToolCallDefault(
          id: 'call-1',
          name: 'search',
          arguments: {'limit': 3},
        ),
        definition: const ToolDefinition(
          name: 'search',
          description: 'Searches.',
          parameters: {
            'type': 'object',
            'properties': {
              'limit': {'type': 'integer'},
            },
          },
          onProgress: 'Searching',
          onSuccess: 'Searched',
          onError: 'Search failed',
        ),
        identity: const ToolCallIdentity(
          conversationId: 'conversation-1',
          agentId: 'agent-1',
          responseId: 'r',
          callId: 'call-1',
        ),
        outputPath: 'outputs/conversation-1/agent-1/tools/call-1',
        maxOutputChars: defaultMaxToolCallCharacters,
      );

      requests.add(request);
      await request.response;

      expect(seen!.arguments, request.call.arguments);
      expect(seen!.callId, 'call-1');
    },
  );

  test('hands the responder the write path the request names', () async {
    final requests = StreamController<ToolCallRequest>();
    ToolCallInvocation? seen;
    final router = ToolRouter(
      requester: _requesterFor(requests),
      records: _MockToolRecordIndex(),
      responders: {
        'search': _Responder((invocation) async {
          seen = invocation;
          return Job.done('found');
        }),
      },
    );
    addTearDown(() async {
      await requests.close();
      await router.dispose();
    });
    final request = _request();

    requests.add(request);
    await request.response;

    expect(seen!.outputPath, request.outputPath);
  });

  test('fails an unknown tool without invoking a responder', () async {
    await withClock(_frozen, () async {
      final requests = StreamController<ToolCallRequest>();
      final router = ToolRouter(
        requester: _requesterFor(requests),
        records: _MockToolRecordIndex(),
        responders: const {},
      );
      addTearDown(() async {
        await requests.close();
        await router.dispose();
      });
      final request = _request();

      requests.add(request);

      expect(
        await request.response,
        const ToolCallFailed(
          callId: 'call-1',
          toolName: 'search',
          message: 'No such tool: search.',
          elapsedMs: 0,
        ),
      );
    });
  });

  test('turns a responder exception into a terminal failure', () async {
    final requests = StreamController<ToolCallRequest>();
    final router = ToolRouter(
      requester: _requesterFor(requests),
      records: _MockToolRecordIndex(),
      responders: {
        'search': _Responder((_) => throw StateError('search broke')),
      },
    );
    addTearDown(() async {
      await requests.close();
      await router.dispose();
    });
    final request = _request();

    requests.add(request);

    expect(
      (await request.response as ToolCallFailed).message,
      contains('search broke'),
    );
  });

  test('hands a background job back then reports it to its caller', () async {
    await withClock(_frozen, () async {
      final requests = StreamController<ToolCallRequest>();
      final requester = _requesterFor(requests);
      final job = _DeferredJob()..handoff('working');
      final router = ToolRouter(
        requester: requester,
        records: _MockToolRecordIndex(),
        responders: {'search': _Responder((_) async => job)},
      );
      addTearDown(() async {
        await requests.close();
        await router.dispose();
      });
      final request = _request();

      requests.add(request);

      expect(
        await request.response,
        const ToolCallInBackground(
          callId: 'call-1',
          toolName: 'search',
          content: 'working',
          elapsedMs: 0,
        ),
      );
      job.complete(const JobSucceeded('finished'));
      await _pump();

      final report =
          verify(() => requester.deliverReport(captureAny())).captured.single
              as JobReport;
      expect(report.callId, 'call-1');
      expect(report.outcome, isA<JobSucceeded>());
    });
  });

  test(
    'captures the output extent separately at handoff and settlement',
    () async {
      final requests = StreamController<ToolCallRequest>();
      final requester = _requesterFor(requests);
      final records = _MockToolRecordIndex();
      final job = _DeferredJob()..handoff('pending');
      final request = _request(name: 'bash');
      var extent = 17;
      when(
        () => records.extent(request.identity),
      ).thenAnswer((_) async => extent);
      final router = ToolRouter(
        requester: requester,
        records: records,
        responders: {
          'bash': _Responder((invocation) async {
            expect(invocation.identity, same(request.identity));
            return job;
          }),
        },
      );
      addTearDown(() async {
        await requests.close();
        await router.dispose();
      });
      requests.add(request);
      expect(await request.response, isA<ToolCallInBackground>());
      expect(request.readableBytes, 17);
      extent = 61;
      job.complete(const JobSucceeded('done'));
      await _pump();
      final report =
          verify(() => requester.deliverReport(captureAny())).captured.single
              as JobReport;
      expect(report.readableBytes, 61);
      expect(request.readableBytes, 17);
    },
  );

  test(
    'records the exact terminal extent before releasing a foreground request',
    () async {
      final requests = StreamController<ToolCallRequest>();
      final records = _MockToolRecordIndex();
      final request = _request(name: 'bash');
      final measure = Completer<int?>();
      when(
        () => records.extent(request.identity),
      ).thenAnswer((_) => measure.future);
      final router = ToolRouter(
        requester: _requesterFor(requests),
        records: records,
        responders: {'bash': _Responder((_) async => Job.done('done'))},
      );
      addTearDown(() async {
        await requests.close();
        await router.dispose();
      });
      requests.add(request);
      await _pump();
      expect(request.isSettled, isFalse);
      measure.complete(44);
      expect(await request.response, isA<ToolCallSucceeded>());
      expect(request.readableBytes, 44);
    },
  );

  test('holds a cancelled launch until its late job really exits', () async {
    final requests = StreamController<ToolCallRequest>();
    final pending = Completer<Job>();
    final child = _DeferredJob();
    var launches = 0;
    final router = ToolRouter(
      requester: _requesterFor(requests),
      records: _MockToolRecordIndex(),
      responders: {
        'search': _Responder((_) {
          launches++;
          return pending.future;
        }),
      },
    );
    addTearDown(() async {
      await requests.close();
      await router.dispose();
    });
    final first = _request();
    final duplicate = _request();
    requests
      ..add(first)
      ..add(duplicate);
    await pumpEventQueue();
    expect(launches, 1);
    expect(await duplicate.response, isA<ToolCallFailed>());
    expect(router.entries.single.identity, first.identity);

    router.stopAllJobs();
    pending.complete(child);
    await pumpEventQueue();
    expect(child.stops, 1);
    expect(router.entries.single.identity, first.identity);
    child.complete(const JobCanceled('stopped'));
    await first.response;
    expect(router.entries, isEmpty);
  });

  test('holds the same call id of two conversations apart', () async {
    final requests = StreamController<ToolCallRequest>();
    final jobs = [
      _DeferredJob()..handoff('one'),
      _DeferredJob()..handoff('two'),
    ];
    var served = 0;
    final router = ToolRouter(
      requester: _requesterFor(requests),
      records: _MockToolRecordIndex(),
      responders: {'search': _Responder((_) async => jobs[served++])},
    );
    addTearDown(() async {
      await requests.close();
      await router.dispose();
    });
    final first = _request();
    final second = _request(conversationId: 'conversation-2');

    requests
      ..add(first)
      ..add(second);
    await first.response;
    await second.response;

    expect(router.entries, hasLength(2));
  });

  test('stops the job of a call canceled from the other side', () async {
    final requests = StreamController<ToolCallRequest>();
    final job = _DeferredJob();
    final router = ToolRouter(
      requester: _requesterFor(requests),
      records: _MockToolRecordIndex(),
      responders: {'search': _Responder((_) async => job)},
    );
    addTearDown(() async {
      await requests.close();
      await router.dispose();
    });
    final request = _request();

    requests.add(request);
    await _pump();

    request.settle(
      const ToolCallCanceled(
        callId: 'call-1',
        toolName: 'search',
        message: 'The tool call was interrupted.',
      ),
    );
    await _pump();

    expect(job.stops, 1);
    job.complete(const JobCanceled('stopped'));
    expect(await request.response, isA<ToolCallCanceled>());
  });

  test('a job that settled before its handoff settles the call once', () async {
    final requests = StreamController<ToolCallRequest>();
    final job = _DeferredJob()
      ..complete(const JobSucceeded('finished'))
      ..handoff('too late');
    final router = ToolRouter(
      requester: _requesterFor(requests),
      records: _MockToolRecordIndex(),
      responders: {'search': _Responder((_) async => job)},
    );
    addTearDown(() async {
      await requests.close();
      await router.dispose();
    });
    final request = _request();

    requests.add(request);

    final response = await request.response;
    expect(response, isA<ToolCallSucceeded>());
    expect(response, isNot(isA<ToolCallInBackground>()));
  });

  test('publishes an unsettled job, then drops it once it settles', () async {
    final requests = StreamController<ToolCallRequest>();
    final job = _DeferredJob();
    final router = ToolRouter(
      requester: _requesterFor(requests),
      records: _MockToolRecordIndex(),
      responders: {'search': _Responder((_) async => job)},
    );
    addTearDown(() async {
      await requests.close();
      await router.dispose();
    });
    final held = <List<JobEntry>>[];
    final subscription = router.jobs.listen(held.add);
    addTearDown(subscription.cancel);

    requests.add(_request());
    await _pump();
    await _pump();

    expect(held.single.single.call.id, 'call-1');

    job.complete(const JobSucceeded('finished'));
    await _pump();
    await _pump();

    expect(held.last, isEmpty);
  });

  test('stops the held jobs of the calls their agent abandoned', () async {
    final requests = StreamController<ToolCallRequest>();
    final abandoned = StreamController<ToolCallsAbandoned>();
    final jobs = [
      _DeferredJob()..handoff('one'),
      _DeferredJob()..handoff('two'),
    ];
    var served = 0;
    final router = ToolRouter(
      requester: _requesterFor(requests, abandoned: abandoned.stream),
      records: _MockToolRecordIndex(),
      responders: {'search': _Responder((_) async => jobs[served++])},
    );
    addTearDown(() async {
      await requests.close();
      await abandoned.close();
      await router.dispose();
    });
    final mine = _request();
    final theirs = _request(conversationId: 'conversation-2');
    requests
      ..add(mine)
      ..add(theirs);
    await mine.response;
    await theirs.response;

    abandoned.add(
      ToolCallsAbandoned(
        calls: {
          _request().identity,
          _request(id: 'never-held').identity,
          const ToolCallIdentity(
            conversationId: 'conversation-1',
            agentId: 'agent-1',
            responseId: 'other',
            callId: 'call-2',
          ),
        },
      ),
    );
    await _pump();

    expect(jobs.first.stops, 1);
    expect(jobs.last.stops, 0);
  });

  test('stopAllJobs stops held jobs and leaves the router serving', () async {
    final requests = StreamController<ToolCallRequest>();
    final background = _DeferredJob()..handoff('working');
    var served = 0;
    final router = ToolRouter(
      requester: _requesterFor(requests),
      records: _MockToolRecordIndex(),
      responders: {
        'search': _Responder(
          (_) async => served++ == 0 ? background : Job.done('found'),
        ),
      },
    );
    addTearDown(() async {
      await requests.close();
      await router.dispose();
    });

    final backgrounded = _request();
    requests.add(backgrounded);
    await backgrounded.response;

    router.stopAllJobs();

    expect(background.stops, 1);

    // Unlike dispose, this ends the work and not the router: whatever asked
    // for the stop is still there to make the next call.
    final next = _request(id: 'call-2');
    requests.add(next);

    expect(await next.response, isA<ToolCallSucceeded>());
  });

  test('dispose stops every held job', () async {
    final requests = StreamController<ToolCallRequest>();
    final pending = _DeferredJob();
    final background = _DeferredJob()..handoff('working');
    var served = 0;
    final router = ToolRouter(
      requester: _requesterFor(requests),
      records: _MockToolRecordIndex(),
      responders: {
        'search': _Responder((_) async => served++ == 0 ? background : pending),
      },
    );
    addTearDown(requests.close);

    final backgrounded = _request();
    requests.add(backgrounded);
    await backgrounded.response;
    requests.add(_request(id: 'call-2'));
    await _pump();
    await _pump();

    await router.dispose();

    expect(background.stops, 1);
    expect(pending.stops, 1);
  });

  group('output bounds', () {
    test('tells the responder how much room the answer has', () async {
      final requests = StreamController<ToolCallRequest>();
      ToolCallInvocation? seen;
      final router = ToolRouter(
        requester: _requesterFor(requests),
        records: _MockToolRecordIndex(),
        responders: {
          'search': _Responder((invocation) async {
            seen = invocation;
            return Job.done('found');
          }),
        },
      );
      addTearDown(() async {
        await requests.close();
        await router.dispose();
      });

      final request = _request(maxOutputChars: 640);
      requests.add(request);
      await request.response;

      expect(seen?.maxOutputChars, 640);
    });

    test('refuses a call with no room without running the tool', () async {
      final requests = StreamController<ToolCallRequest>();
      var ran = false;
      final router = ToolRouter(
        requester: _requesterFor(requests),
        records: _MockToolRecordIndex(),
        responders: {
          'search': _Responder((_) async {
            ran = true;
            return Job.done('found');
          }),
        },
      );
      addTearDown(() async {
        await requests.close();
        await router.dispose();
      });

      final request = _request(maxOutputChars: 0);
      requests.add(request);
      final response = await request.response;

      expect(ran, isFalse);
      expect(response, isA<ToolCallFailed>());
      expect(
        (response as ToolCallFailed).message,
        contains('No context left'),
      );
    });

    test('refuses a call whose room has gone negative', () async {
      final requests = StreamController<ToolCallRequest>();
      var ran = false;
      final router = ToolRouter(
        requester: _requesterFor(requests),
        records: _MockToolRecordIndex(),
        responders: {
          'search': _Responder((_) async {
            ran = true;
            return Job.done('found');
          }),
        },
      );
      addTearDown(() async {
        await requests.close();
        await router.dispose();
      });

      final request = _request(maxOutputChars: -120);
      requests.add(request);

      expect(await request.response, isA<ToolCallFailed>());
      expect(ran, isFalse);
    });

    test('fails an answer that outgrew the room it was given', () async {
      final requests = StreamController<ToolCallRequest>();
      final router = ToolRouter(
        requester: _requesterFor(requests),
        records: _MockToolRecordIndex(),
        responders: {'search': _Responder((_) async => Job.done('x' * 41))},
      );
      addTearDown(() async {
        await requests.close();
        await router.dispose();
      });

      final request = _request(maxOutputChars: 40);
      requests.add(request);
      final response = await request.response;

      expect(response, isA<ToolCallFailed>());
      expect((response as ToolCallFailed).message, contains('41 characters'));
      expect(response.message, contains('40 allowed'));
    });

    test('keeps what a failed answer produced for the user', () async {
      const exit = ExitContribution(status: ExitedWithCode(2));
      final requests = StreamController<ToolCallRequest>();
      final router = ToolRouter(
        requester: _requesterFor(requests),
        records: _MockToolRecordIndex(),
        responders: {
          'search': _Responder(
            (_) async => Job.failed('nope', contribution: exit),
          ),
        },
      );
      addTearDown(() async {
        await requests.close();
        await router.dispose();
      });

      final request = _request();
      requests.add(request);
      final response = await request.response;

      expect(response, isA<ToolCallFailed>());
      expect(response.contribution, exit);
    });

    test('keeps what an outgrown answer produced for the user', () async {
      // The answer is replaced for the model; what the call did is not
      // undone by that, so the user still gets to see it.
      const exit = ExitContribution(status: ExitedWithCode(0));
      final requests = StreamController<ToolCallRequest>();
      final router = ToolRouter(
        requester: _requesterFor(requests),
        records: _MockToolRecordIndex(),
        responders: {
          'search': _Responder(
            (_) async => Job.done('x' * 41, contribution: exit),
          ),
        },
      );
      addTearDown(() async {
        await requests.close();
        await router.dispose();
      });

      final request = _request(maxOutputChars: 40);
      requests.add(request);
      final response = await request.response;

      expect(response, isA<ToolCallFailed>());
      expect(response.contribution, exit);
    });

    test('passes an answer that exactly fills the room', () async {
      final requests = StreamController<ToolCallRequest>();
      final router = ToolRouter(
        requester: _requesterFor(requests),
        records: _MockToolRecordIndex(),
        responders: {'search': _Responder((_) async => Job.done('x' * 40))},
      );
      addTearDown(() async {
        await requests.close();
        await router.dispose();
      });

      final request = _request(maxOutputChars: 40);
      requests.add(request);

      expect(await request.response, isA<ToolCallSucceeded>());
    });

    test('measures failure detail, not just successful content', () async {
      final requests = StreamController<ToolCallRequest>();
      final router = ToolRouter(
        requester: _requesterFor(requests),
        records: _MockToolRecordIndex(),
        responders: {
          'search': _Responder(
            (_) async => Job.failed('nope', content: 'x' * 200),
          ),
        },
      );
      addTearDown(() async {
        await requests.close();
        await router.dispose();
      });

      final request = _request(maxOutputChars: 40);
      requests.add(request);
      final response = await request.response;

      expect(response, isA<ToolCallFailed>());
      expect((response as ToolCallFailed).message, contains('over the 40'));
    });

    test('fails a handoff that outgrew the room it was given', () async {
      final requests = StreamController<ToolCallRequest>();
      final job = _DeferredJob();
      final router = ToolRouter(
        requester: _requesterFor(requests),
        records: _MockToolRecordIndex(),
        responders: {'search': _Responder((_) async => job)},
      );
      addTearDown(() async {
        await requests.close();
        await router.dispose();
      });

      final request = _request(maxOutputChars: 40);
      requests.add(request);
      await _pump();
      job.handoff('x' * 41);

      expect(await request.response, isA<ToolCallFailed>());
    });
  });
}

Future<void> _pump() => Future<void>.delayed(Duration.zero);

class _MockToolRequester extends Mock implements ToolRequester {}

class _MockToolRecordIndex extends Mock implements ToolRecordIndex {}

/// A requester whose calls arrive from [requests], and whose abandoned calls
/// from [abandoned].
_MockToolRequester _requesterFor(
  StreamController<ToolCallRequest> requests, {
  Stream<ToolCallsAbandoned> abandoned = const Stream.empty(),
}) {
  final requester = _MockToolRequester();
  final registration = _Registration();
  when(() => registration.resumed).thenAnswer((_) async {});
  when(() => registration.current).thenReturn(true);
  when(() => requester.claim(any())).thenReturn(registration);
  when(
    () => requester.deliverReport(any()),
  ).thenAnswer((_) async => const JobRecorded());
  when(() => requester.toolRequests).thenAnswer((_) => requests.stream);
  when(() => requester.abandonedCalls).thenAnswer((_) => abandoned);
  return requester;
}

ToolCallRequest _request({
  String name = 'search',
  Future<void>? barrier,
  String id = 'call-1',
  String conversationId = 'conversation-1',
  int maxOutputChars = defaultMaxToolCallCharacters,
}) => ToolCallRequest(
  ToolCallDefault(id: id, name: name, arguments: const {}),
  generationEnded: barrier,
  definition: _definition,
  identity: ToolCallIdentity(
    conversationId: conversationId,
    agentId: 'agent-1',
    responseId: 'r',
    callId: id,
  ),
  outputPath: 'outputs/$conversationId/agent-1/tools/$id',
  maxOutputChars: maxOutputChars,
);

final class _Responder implements ToolResponder {
  _Responder(this._respond);

  final Future<Job> Function(ToolCallInvocation) _respond;

  @override
  ToolDefinitions get definitions => ToolDefinitions([_definition]);

  @override
  Future<Job> respond(ToolCallInvocation invocation, ToolDispatch dispatch) =>
      _respond(invocation);
}

final class _DeferredJob implements Job {
  final _settled = Completer<JobOutcome>();
  final _background = Completer<String>();
  JobOutcome? _outcome;
  int stops = 0;

  @override
  JobOutcome? get outcome => _outcome;

  @override
  Future<String> get inBackground => _background.future;

  @override
  Future<JobOutcome> get settled => _settled.future;

  void handoff(String content) => _background.complete(content);

  void complete(JobOutcome outcome) {
    _outcome = outcome;
    _settled.complete(outcome);
  }

  @override
  void stop() => stops++;
}
