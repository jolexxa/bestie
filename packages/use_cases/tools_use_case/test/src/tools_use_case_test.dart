import 'dart:async';

import 'package:agent_repository/agent_repository.dart';
import 'package:built_in_server_repository/built_in_server_repository.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:config_repository/config_repository.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:platform_repository/platform_repository.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tool_record_repository/tool_record_repository.dart';
import 'package:tools_use_case/tools_use_case.dart';

class _MockAgentRepository extends Mock implements AgentRepository {}

class _MockAgentSession extends Mock implements AgentSession {}

class _MockAgentTranscript extends Mock implements AgentTranscript {}

class _MockToolRecordRepository extends Mock implements ToolRecordRepository {}

class _MockConfig extends Mock implements ConfigKeyResolver {}

const _search = ToolDefinition(
  name: 'search',
  description: 'Searches.',
  parameters: {},
  onProgress: 'Searching',
  onSuccess: 'Searched',
  onError: 'Search failed',
);

const _read = ToolDefinition(
  name: 'read',
  description: 'Reads.',
  parameters: {},
  onProgress: 'Reading',
  onSuccess: 'Read',
  onError: 'Read failed',
);

extension on Command {
  CommandFlow get flow => body as CommandFlow;
}

class _Server extends Mock implements BuiltInServerRepository {}

class _Platform extends Mock implements OSPlatformRepository {}

void main() {
  final configKeys = ToolsConfigKeys.defaults();

  late StreamController<ToolCallRequest> requests;
  late _MockAgentRepository agents;
  late _MockAgentSession primary;
  late _MockToolRecordRepository records;
  late _MockConfig config;

  setUp(() {
    requests = StreamController<ToolCallRequest>();
    agents = _MockAgentRepository();
    primary = _MockAgentSession();
    records = _MockToolRecordRepository();
    config = _MockConfig();
    when(() => agents.toolRequests).thenAnswer((_) => requests.stream);
    when(
      () => agents.abandonedCalls,
    ).thenAnswer((_) => const Stream<ToolCallsAbandoned>.empty());
    final transcript = _MockAgentTranscript();
    when(() => primary.transcript).thenReturn(transcript);
    when(() => primary.stream).thenAnswer((_) => const Stream.empty());
    when(() => transcript.conversationId).thenReturn('conversation-1');
    when(() => transcript.transcript).thenReturn(
      Transcript(id: TranscriptId.v7(), revision: 1, entries: const []),
    );
    when(
      () => config.resolve(configKeys.inspectorHistory.global),
    ).thenReturn(8);
  });

  tearDown(() => requests.close());

  ToolsUseCase useCaseWith(List<ToolResponder> responders) {
    final useCase = ToolsUseCase(
      server: _Server(),
      platform: _Platform(),
      agents: agents,
      primary: primary,
      records: records,
      layout: ConversationLayout(conversationsDir: '/out', path: p.posix),
      responders: {
        for (final responder in responders)
          responder.definitions.definitions.single.name: responder,
      },
      config: config,
      configKeys: configKeys,
    );
    addTearDown(useCase.dispose);
    return useCase;
  }

  test('gives a call to the feature that offers that tool', () async {
    final searcher = _Responder(_search, (_) async => Job.done('found'));
    final reader = _Responder(_read, (_) async => Job.done('read'));
    useCaseWith([searcher, reader]);

    final request = _request(_read);
    requests.add(request);
    await request.response;

    expect(reader.calls, 1);
    expect(searcher.calls, 0);
  });

  test('counts a job that outlives the call it came from', () async {
    final job = _BackgroundJob();
    final useCase = useCaseWith([_Responder(_search, (_) async => job)]);
    final counts = <int>[];
    final subscription = useCase.activeJobs.listen(counts.add);
    addTearDown(subscription.cancel);

    final request = _request(_search);
    requests.add(request);
    await request.response;

    expect(useCase.activeJobs.value, 1);
    expect(counts, [0, 1]);

    job.complete(const JobSucceeded('finished'));
    await _pump();
    await _pump();

    expect(useCase.activeJobs.value, 0);
    expect(counts, [0, 1, 0]);
  });

  test('publishes background jobs by agent, labeled for their rows', () async {
    final job = _BackgroundJob();
    final useCase = useCaseWith([_Responder(_search, (_) async => job)]);
    final seen = <Map<AgentSessionId, List<JobRunningInBackground>>>[];
    final subscription = useCase.backgroundJobs.listen(seen.add);
    addTearDown(subscription.cancel);

    final request = _request(_search);
    requests.add(request);
    await request.response;
    await _pump();

    final running = useCase.backgroundJobs.value['agent-1']!.single;
    expect(running.callId, 'call-1');
    expect(running.toolName, 'search');
    expect(running.labelTemplate, 'Searching');

    job.complete(const JobSucceeded('finished'));
    await _pump();
    await _pump();

    expect(useCase.backgroundJobs.value, isEmpty);
    expect(seen.map((jobs) => jobs.length), [0, 1, 0]);
  });

  test('a foreground call never shows as a background job', () async {
    final useCase = useCaseWith([
      _Responder(_search, (_) async => Job.done('found')),
    ]);

    final request = _request(_search);
    requests.add(request);
    await request.response;
    await _pump();

    expect(useCase.backgroundJobs.value, isEmpty);
  });

  test('a late listener opens on the current count', () async {
    final job = _BackgroundJob();
    final useCase = useCaseWith([_Responder(_search, (_) async => job)]);

    final request = _request(_search);
    requests.add(request);
    await request.response;

    expect(useCase.activeJobs, emits(1));
  });

  test('stopJobs stops what is held and keeps serving the next call', () async {
    final held = _BackgroundJob();
    var served = 0;
    final useCase = useCaseWith([
      _Responder(
        _search,
        (_) async => served++ == 0 ? held : Job.done('found'),
      ),
    ]);

    final backgrounded = _request(_search);
    requests.add(backgrounded);
    await backgrounded.response;

    useCase.stopJobs();

    expect(held.stops, 1);

    // Unlike dispose, this ends the work and not the feature: whatever asked
    // for the stop is still there to make the next call.
    final next = _request(_search, id: 'call-2');
    requests.add(next);

    expect(await next.response, isA<ToolCallSucceeded>());
  });

  test("stopJobsOf stops one agent's background jobs and no one "
      "else's", () async {
    final mine = _BackgroundJob();
    final theirs = _BackgroundJob();
    final jobs = [mine, theirs];
    final useCase = useCaseWith([
      _Responder(_search, (_) async => jobs.removeAt(0)),
    ]);
    final first = _request(_search);
    final second = _request(_search, id: 'call-2', agentId: 'agent-2');
    requests
      ..add(first)
      ..add(second);
    await first.response;
    await second.response;
    await _pump();

    expect(useCase.stopJobsOf('agent-1'), isA<JobsStopping>());
    expect(mine.stops, 1);
    expect(theirs.stops, 0);
    expect(useCase.stopJobsOf('agent-3'), isA<NoJobsRunning>());
  });

  test('stopJob stops that one job, matched by agent as well as call '
      'id', () async {
    final mine = _BackgroundJob();
    final sameCallId = _BackgroundJob();
    final jobs = [mine, sameCallId];
    final useCase = useCaseWith([
      _Responder(_search, (_) async => jobs.removeAt(0)),
    ]);
    final first = _request(_search);
    final second = _request(_search, agentId: 'agent-2');
    requests
      ..add(first)
      ..add(second);
    await first.response;
    await second.response;
    await _pump();
    final running = useCase.backgroundJobs.value['agent-1']!.single;

    expect(useCase.stopJob(running), isA<JobsStopping>());
    expect(mine.stops, 1);
    expect(sameCallId.stops, 0);

    mine.complete(const JobSucceeded('stopped'));
    await _pump();
    await _pump();

    expect(useCase.stopJob(running), isA<NoJobsRunning>());
  });

  test('contributes a stop-jobs command gated on active jobs', () async {
    final job = _BackgroundJob();
    final useCase = useCaseWith([_Responder(_search, (_) async => job)]);
    final command = useCase.commands.single;
    expect(command.id, 'tools.stopJobs');
    expect(command.flow.next(const Answers.empty()), isNull);

    final gates = <Availability>[];
    final subscription = command.availability.listen(gates.add);
    addTearDown(subscription.cancel);
    await _pump();
    expect(gates.single, isA<Unavailable>());
    expect((gates.single as Unavailable).reason, 'no active jobs');

    expect(
      await command.flow.invoke(const Answers.empty()),
      isA<CommandRejected>(),
    );

    final request = _request(_search);
    requests.add(request);
    await request.response;
    await _pump();
    expect(gates.last, isA<Available>());

    // A listener arriving late is seeded with the current state.
    final lateGates = <Availability>[];
    final lateSubscription = command.availability.listen(lateGates.add);
    addTearDown(lateSubscription.cancel);
    await _pump();
    expect(lateGates.first, isA<Available>());

    expect(await command.flow.invoke(const Answers.empty()), isA<CommandRan>());
    expect(job.stops, 1);
  });

  test('dispose stops every job it still holds', () async {
    final job = _BackgroundJob();
    final useCase = ToolsUseCase(
      server: _Server(),
      platform: _Platform(),
      agents: agents,
      primary: primary,
      records: records,
      layout: ConversationLayout(conversationsDir: '/out', path: p.posix),
      responders: {_search.name: _Responder(_search, (_) async => job)},
      config: config,
      configKeys: configKeys,
    );

    final request = _request(_search);
    requests.add(request);
    await request.response;
    final ended = expectLater(useCase.activeJobs, emitsThrough(emitsDone));

    await useCase.dispose();
    await ended;

    expect(job.stops, 1);
  });

  test('answers for a call that left no text record', () async {
    when(
      () => records.sizeOf('/out/conversation-1/agent-1/tools/call-1'),
    ).thenAnswer((_) async => null);
    final useCase = useCaseWith([]);

    expect(
      await useCase.watchRecord('call-1', agentId: 'agent-1').toList(),
      [const ToolRecordNone()],
    );
  });
}

Future<void> _pump() => Future<void>.delayed(Duration.zero);

ToolCallRequest _request(
  ToolDefinition definition, {
  String id = 'call-1',
  String agentId = 'agent-1',
}) => ToolCallRequest(
  ToolCallDefault(id: id, name: definition.name, arguments: const {}),
  definition: definition,
  conversationId: 'conversation-1',
  agentId: agentId,
  outputPath: 'outputs/conversation-1/$agentId/tools/$id',
  maxOutputChars: 4000,
);

final class _Responder implements ToolResponder {
  _Responder(this._definition, this._respond);

  final ToolDefinition _definition;
  final Future<Job> Function(ToolCallInvocation) _respond;

  int calls = 0;

  @override
  ToolDefinitions get definitions => ToolDefinitions([_definition]);

  @override
  Future<Job> respond(ToolCallInvocation invocation) {
    calls++;
    return _respond(invocation);
  }
}

/// A job that goes to the background on creation and settles when told, so a
/// test can hold it across the call it came from.
final class _BackgroundJob implements Job {
  _BackgroundJob() {
    _background.complete('working');
  }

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

  void complete(JobOutcome outcome) {
    _outcome = outcome;
    _settled.complete(outcome);
  }

  @override
  void stop() => stops++;
}
