import 'package:bestie_chat_view/src/state/agents_zone/agents_zone.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:logic_blocks/logic_blocks.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

SubagentSummary _subagent(
  String id, {
  WorkerStatus status = WorkerStatus.running,
}) => WorkerSummary(
  id: id,
  name: AgentName(id.toUpperCase()),
  status: status,
);

JobRunningInBackground _job(String callId, {String toolName = 'bash'}) =>
    JobRunningInBackground(
      identity: ToolCallIdentity(
        conversationId: 'conversation',
        agentId: 'agent',
        responseId: 'r',
        callId: callId,
      ),
      toolName: toolName,
    );

final SubagentSummary _scout = _subagent('scout');
final SubagentSummary _tester = _subagent('tester');

void main() {
  late AgentsZoneLogic logic;
  late List<AgentsZoneOutput> outputs;
  late LogicBlockBinding<AgentsZoneState> binding;

  setUp(() {
    logic = AgentsZoneLogic()..start();
    outputs = [];
    binding = logic.bind()..onOutput<AgentsZoneOutput>(outputs.add);
  });

  tearDown(() {
    binding.dispose();
    logic.dispose();
  });

  void roster(List<SubagentSummary> subagents) =>
      logic.input(ZoneRosterChanged(subagents));

  void jobs(Map<AgentSessionId, List<JobRunningInBackground>> jobs) =>
      logic.input(ZoneJobsChanged(jobs));

  Iterable<String> highlightedJobIds() =>
      outputs.whereType<JobHighlighted>().map((output) => output.job.callId);

  group('idle', () {
    test('rests on the primary, with nothing to show', () {
      expect(logic.value, isA<ZoneIdle>());
      expect(logic.value.agents.single, isA<PrimaryAgent>());
      expect(logic.value.highlightedAgent.id, primaryAgentSessionId);
      expect(logic.value.shown, isFalse);
      expect(logic.value.rows, 1);
      expect(logic.value.escape, isA<NothingToStop>());
      expect(logic.value.agentLook(0), ZoneRowLook.focused);
      expect(logic.value.jobLook(0), ZoneRowLook.rest);
    });

    test('an external worker selection browses without echoing the switch', () {
      roster([_scout]);
      logic.input(const ZoneShowSession('scout'));
      expect(logic.value, isA<BrowsingAgents>());
      expect(logic.value.highlightedAgent.id, 'scout');
      expect(outputs, isEmpty);
    });

    test('refuses focus with nothing to show', () {
      logic.input(const EnterZone());

      expect(logic.value, isA<ZoneIdle>());
    });

    test('shows once a subagent joins, or the primary runs a job', () {
      roster([_scout]);
      expect(logic.value.shown, isTrue);

      roster(const []);
      jobs({
        primaryAgentSessionId: [_job('call-1')],
      });
      expect(logic.value.shown, isTrue);
    });

    test('ignores jobs of an agent no longer on the roster', () {
      jobs({
        'gone': [_job('call-1')],
      });

      expect(logic.value.shown, isFalse);
      expect(logic.value.rows, 1);
    });

    test('takes the height of the taller tray', () {
      roster([_scout]);
      expect(logic.value.rows, 2);

      jobs({
        'scout': [_job('call-1'), _job('call-2'), _job('call-3')],
      });
      expect(logic.value.rows, 3);
      expect(logic.value.jobsOf('scout'), hasLength(3));
      expect(logic.value.jobsOf(primaryAgentSessionId), isEmpty);
    });

    test('a call keeps its composer and never counts as delegated work', () {
      roster([
        const VoiceSummary(
          id: 'call',
          callNumber: 1,
          status: VoiceStatus.active,
        ),
        _scout,
      ]);
      logic.input(const ZoneShowSession('call'));
      expect(logic.value, isA<ZoneIdle>());
      expect(logic.value.highlightedAgent.id, 'call');
      expect(logic.value.running, 1);
      expect(outputs, isEmpty);
      logic.input(const EnterZone());
      expect(logic.value.escape, isA<NothingToStop>());
      roster([_scout]);
      expect(logic.value.highlightedAgent.id, primaryAgentSessionId);
      expect((outputs.single as AgentHighlighted).id, primaryAgentSessionId);
    });

    test('hangup keeps the transcript selected and transfers the keys', () {
      VoiceSummary call(VoiceStatus status) => VoiceSummary(
        id: 'first',
        callNumber: 1,
        status: status,
      );
      roster([call(VoiceStatus.active)]);
      logic.input(const ZoneShowSession('first'));
      expect(logic.value, isA<ZoneIdle>());
      expect(logic.value.dismissibleVoice, isNull);

      roster([call(VoiceStatus.ending)]);
      expect(logic.value, isA<BrowsingAgents>());
      expect(logic.value.highlightedAgent.id, 'first');
      expect(logic.value.dismissibleVoice, isNull);
      final ended = call(VoiceStatus.ended);
      roster([ended]);
      expect(logic.value.highlightedAgent.id, 'first');
      expect(logic.value.dismissibleVoice, 'first');
      expect(logic.value.escape, isA<NothingToStop>());
      expect(logic.value.running, 0);
      expect(outputs, isEmpty);

      const next = VoiceSummary(
        id: 'next',
        callNumber: 2,
        status: VoiceStatus.active,
      );
      roster([ended, next]);
      logic.input(const ZoneShowSession('next'));
      expect(logic.value, isA<ZoneIdle>());
      expect(logic.value.highlightedAgent.id, 'next');
      logic.input(const ZoneShowSession('first'));
      expect(logic.value, isA<BrowsingAgents>());
      expect(logic.value.dismissibleVoice, 'first');
      roster([next]);
      expect(logic.value.highlightedAgent.id, primaryAgentSessionId);
      expect((outputs.single as AgentHighlighted).id, primaryAgentSessionId);
    });

    test('counts the subagents still running', () {
      roster([
        _scout,
        _subagent('done', status: WorkerStatus.completed),
        _tester,
      ]);

      expect(logic.value.running, 2);
    });

    test("a click on a job opens the primary's jobs", () {
      jobs({
        primaryAgentSessionId: [_job('call-1'), _job('call-2')],
      });

      logic.input(const ZoneSelectJob(1));

      expect(logic.value, isA<BrowsingJobs>());
      expect(highlightedJobIds(), ['call-2']);
    });

    test('a click on a job with no jobs stays put', () {
      roster([_scout]);

      logic.input(const ZoneSelectJob(0));

      expect(logic.value, isA<ZoneIdle>());
    });
  });

  group('browsing agents', () {
    setUp(() {
      roster([_scout, _tester]);
      logic.input(const EnterZone());
    });

    test('opens on the primary', () {
      expect(logic.value, isA<BrowsingAgents>());
      expect(logic.value.highlightedAgent.id, primaryAgentSessionId);
      expect(outputs, isEmpty);
    });

    test('steps down through agents, announcing each, and stops at the '
        'last', () {
      logic
        ..input(const ZoneMoveDown())
        ..input(const ZoneMoveDown())
        ..input(const ZoneMoveDown());

      expect(logic.value.highlightedAgent.id, 'tester');
      expect(
        outputs.whereType<AgentHighlighted>().map((output) => output.id),
        ['scout', 'tester'],
      );
      expect(logic.value.agentLook(2), ZoneRowLook.focused);
      expect(logic.value.agentLook(0), ZoneRowLook.rest);
    });

    test('steps up, and up off the primary leaves the zone', () {
      logic
        ..input(const ZoneMoveDown())
        ..input(const ZoneMoveUp());
      expect(logic.value.highlightedAgent.id, primaryAgentSessionId);

      logic.input(const ZoneMoveUp());
      expect(logic.value, isA<ZoneIdle>());
    });

    test('keeps the highlight on its agent when the roster reorders', () {
      logic.input(const ZoneMoveDown());
      outputs.clear();

      roster([_tester, _scout]);

      expect(logic.value.highlightedAgent.id, 'scout');
      expect(logic.value.agentIndex, 2);
      expect(outputs, isEmpty);
    });

    test('moves the highlight to a neighbour when its agent leaves', () {
      logic
        ..input(const ZoneMoveDown())
        ..input(const ZoneMoveDown());

      roster([_scout]);

      expect(logic.value.highlightedAgent.id, 'scout');
      expect(outputs.last, isA<AgentHighlighted>());
    });

    test(
      'leaves the logic.value, back on the primary, once nothing is left',
      () {
        logic.input(const ZoneMoveDown());

        roster(const []);

        expect(logic.value, isA<ZoneIdle>());
        expect(logic.value.highlightedAgent.id, primaryAgentSessionId);
      },
    );

    test('stays when only the jobs change', () {
      jobs({
        'scout': [_job('call-1')],
      });

      expect(logic.value, isA<BrowsingAgents>());
    });

    test('Escape stops a running subagent, and nothing else', () {
      expect(logic.value.escape, isA<NothingToStop>());

      logic.input(const ZoneMoveDown());
      expect(
        logic.value.escape,
        isA<StopsSubagent>().having((stop) => stop.id, 'id', 'scout'),
      );

      roster([_subagent('scout', status: WorkerStatus.completed), _tester]);
      expect(logic.value.escape, isA<NothingToStop>());
    });

    test('a click focuses that agent, clamped to the roster', () {
      logic.input(const ZoneSelectAgent(9));

      expect(logic.value.highlightedAgent.id, 'tester');
    });

    test('a click from idle focuses the zone', () {
      logic
        ..input(const ExitZone())
        ..input(const ZoneSelectAgent(1));

      expect(logic.value, isA<BrowsingAgents>());
      expect(logic.value.highlightedAgent.id, 'scout');
    });

    test('opens jobs only for an agent that has them', () {
      logic.input(const ZoneOpenJobs());
      expect(logic.value, isA<BrowsingAgents>());

      jobs({
        primaryAgentSessionId: [_job('call-1')],
      });
      logic.input(const ZoneOpenJobs());
      expect(logic.value, isA<BrowsingJobs>());
    });

    test("a click on a job opens the highlighted agent's jobs", () {
      jobs({
        'scout': [_job('call-1'), _job('call-2')],
      });
      logic
        ..input(const ZoneMoveDown())
        ..input(const ZoneSelectJob(1));

      expect(logic.value, isA<BrowsingJobs>());
      expect(highlightedJobIds(), ['call-2']);
    });

    test('exits back to the primary', () {
      logic
        ..input(const ZoneMoveDown())
        ..input(const ExitZone());

      expect(logic.value, isA<ZoneIdle>());
      expect(logic.value.highlightedAgent.id, primaryAgentSessionId);
      expect(outputs.last, isA<AgentHighlighted>());
    });
  });

  group('browsing jobs', () {
    setUp(() {
      roster([_scout, _tester]);
      jobs({
        'scout': [_job('call-1'), _job('call-2'), _job('call-3')],
        'tester': [_job('call-9')],
      });
      logic
        ..input(const EnterZone())
        ..input(const ZoneMoveDown())
        ..input(const ZoneOpenJobs());
    });

    test('opens on the first job, the agent kept filled', () {
      expect(logic.value, isA<BrowsingJobs>());
      expect(highlightedJobIds(), ['call-1']);
      expect(logic.value.highlightedJobs, hasLength(3));
      expect(logic.value.agentLook(1), ZoneRowLook.highlighted);
      expect(logic.value.agentLook(0), ZoneRowLook.rest);
      expect(logic.value.jobLook(0), ZoneRowLook.focused);
      expect(logic.value.jobLook(1), ZoneRowLook.rest);
    });

    test('Escape stops the highlighted job', () {
      expect(
        logic.value.escape,
        isA<StopsJob>().having((stop) => stop.job.callId, 'callId', 'call-1'),
      );
    });

    test('steps through jobs, stopping at either end', () {
      logic
        ..input(const ZoneMoveUp())
        ..input(const ZoneMoveDown())
        ..input(const ZoneMoveDown())
        ..input(const ZoneMoveDown());

      expect(highlightedJobIds(), ['call-1', 'call-2', 'call-3']);
      expect(logic.value.jobLook(2), ZoneRowLook.focused);
    });

    test('a click picks a job', () {
      logic.input(const ZoneSelectJob(2));

      expect(highlightedJobIds(), ['call-1', 'call-3']);
    });

    test('closing returns to the agents and lets the job go', () {
      logic.input(const ZoneCloseJobs());

      expect(logic.value, isA<BrowsingAgents>());
      expect(logic.value.highlightedAgent.id, 'scout');
      expect(outputs.last, isA<JobReleased>());
    });

    test('a click on an agent returns to the agents', () {
      logic.input(const ZoneSelectAgent(2));

      expect(logic.value, isA<BrowsingAgents>());
      expect(logic.value.highlightedAgent.id, 'tester');
      expect(outputs.whereType<JobReleased>(), hasLength(1));
    });

    test('exiting lets the job go and returns to the primary', () {
      logic.input(const ExitZone());

      expect(logic.value, isA<ZoneIdle>());
      expect(outputs.skip(2).map((output) => output.runtimeType), [
        JobReleased,
        AgentHighlighted,
      ]);
    });

    test('keeps the highlight on its job when the jobs reorder or '
        'relabel', () {
      logic.input(const ZoneMoveDown());
      jobs({
        'scout': [_job('call-2', toolName: 'dart'), _job('call-1')],
      });

      expect(logic.value.jobLook(0), ZoneRowLook.focused);
      expect(
        logic.value.escape,
        isA<StopsJob>().having((stop) => stop.job.toolName, 'tool', 'dart'),
      );
      expect(highlightedJobIds(), ['call-1', 'call-2']);
    });

    test('moves the highlight to a neighbour when its job settles', () {
      logic
        ..input(const ZoneMoveDown())
        ..input(const ZoneMoveDown());

      jobs({
        'scout': [_job('call-1'), _job('call-2')],
      });

      expect(highlightedJobIds().last, 'call-2');
      expect(logic.value.jobLook(1), ZoneRowLook.focused);
    });

    test("returns to the agents once the agent's last job settles", () {
      jobs({
        'tester': [_job('call-9')],
      });

      expect(logic.value, isA<BrowsingAgents>());
      expect(outputs.last, isA<JobReleased>());
    });

    test('returns to the agents when its agent leaves the roster', () {
      roster([_tester]);

      expect(logic.value, isA<BrowsingAgents>());
      expect(logic.value.highlightedAgent.id, 'tester');
    });

    test('leaves the zone once nothing is left to show', () {
      roster(const []);

      expect(logic.value, isA<ZoneIdle>());
      expect(outputs.whereType<JobReleased>(), hasLength(1));
    });
  });
}
