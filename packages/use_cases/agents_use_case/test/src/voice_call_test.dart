import 'dart:async';

import 'package:agent_repository/agent_repository.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart'
    show AgentRuntime;
import 'package:agents_use_case/agents_use_case.dart';
import 'package:asset_download_repository/asset_download_repository.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:provider_repository/provider_repository.dart';
import 'package:rxdart/rxdart.dart';
import 'package:speech_repository/speech_repository.dart';
import 'package:test/test.dart';

class _Agents extends Mock implements AgentRepository {}

class _Providers extends Mock implements ProviderRepository {}

class _Runtime extends Mock implements AgentRuntime {}

class _Speech extends Mock implements SpeechRepository {}

class _Session extends Mock implements AgentSession {}

class _Downloads extends Mock implements AssetDownloadRepository {}

const pack = SpeechPackState(
  status: SpeechPackStatus.ready,
  pack: VerifiedSpeechPack(
    directory: 'pack',
    asr: 'asr',
    tts: 'tts',
    codec: 'codec',
    tokenizer: 'tokens',
  ),
);

void main() {
  late _Agents agents;
  late _Providers providers;
  late _Downloads downloads;
  late _Speech speech;
  late StreamController<SpeechEvent> audio;
  late StreamController<TurnEvent> turns;
  late BehaviorSubject<SpeechPackState> packs;
  late VoiceCallCoordinator call;
  late VoiceCallSlot slot;
  late AgentSessionId focus;
  late bool available;
  const id = 'voice1';
  VoiceCallCoordinator coordinator() => VoiceCallCoordinator(
    agents,
    providers,
    () => available,
    (target) => focus = target,
    () => focus,
    speech,
    downloads,
    slot,
    'talk',
    voiceAgentToolDefinitions,
  );

  Future<SubagentStartResult> launch() => agents.openVoice(
    systemPrompt: 'talk',
    tools: voiceAgentToolDefinitions,
    reasoningMode: 'auto',
  );

  void reply(String text) {
    turns
      ..add(TurnText(text))
      ..add(const TurnFinished());
  }

  setUpAll(() {
    registerFallbackValue(
      const SpeechModels(
        asr: 'asr',
        tts: 'tts',
        codec: 'codec',
        tokenizer: 'tokens',
      ),
    );
  });

  setUp(() {
    focus = primaryAgentSessionId;
    available = true;
    agents = _Agents();
    providers = _Providers();
    downloads = _Downloads();
    speech = _Speech();
    turns = StreamController.broadcast(sync: true);
    audio = StreamController.broadcast(sync: true);
    packs = BehaviorSubject.seeded(pack);
    slot = VoiceCallSlot();
    final session = _Session();
    when(() => providers.status).thenReturn(
      ProviderStatusReady(
        model: const ResolvedModel(
          ref: ProviderModelRef(providerId: 'local', modelId: 'chat'),
          name: 'Chat',
          providerName: 'Local',
          contextWindow: 4096,
          supportsTools: true,
        ),
        runtime: _Runtime(),
        maxAgents: 3,
        deviceBytes: null,
      ),
    );
    when(() => downloads.speechPacks).thenAnswer((_) => packs.stream);
    when(downloads.refreshSpeechPack).thenAnswer((_) async => packs.value);
    when(launch).thenAnswer((_) async => const SubagentStarted(id));
    when(() => agents.sessionFor(id)).thenReturn(session);
    when(() => session.turnEvents).thenAnswer((_) => turns.stream);
    when(agents.closeVoice).thenAnswer((_) async {});
    when(() => agents.submitTo(id, any())).thenReturn(true);
    when(() => speech.events).thenAnswer((_) => audio.stream);
    when(
      () => speech.open(any(), muted: any(named: 'muted')),
    ).thenAnswer((_) async => const SpeechOpened());
    when(
      () => speech.setMuted(muted: any(named: 'muted')),
    ).thenAnswer((_) async => const MuteApplied());
    when(
      () => speech.interrupt(any()),
    ).thenAnswer((_) async => const PlaybackStopped());
    when(
      () => speech.speak(any(), any()),
    ).thenAnswer((_) async => const SpeechQueued());
    when(speech.close).thenAnswer((_) async => const SpeechClosed());
    call = coordinator();
  });

  tearDown(() async {
    await call.dispose();
    await audio.close();
    await turns.close();
    await packs.close();
  });

  test('first call offers setup without opening a session or device', () async {
    packs.add(const SpeechPackState(status: SpeechPackStatus.absent));
    final setup = await call.open() as CommandShowPane;
    final content = await setup.pane.content('').first;
    expect(content.rows.first.label, 'Download and install');
    expect(content.rows.map((r) => r.label), contains('Sources and terms'));
    expect(call.state.active, isFalse);
    verifyNever(launch);
    verifyNever(downloads.downloadSpeechPack);
    verifyNever(() => speech.open(any()));
  });

  test('completion is a notification and never opens the microphone', () async {
    packs.add(const SpeechPackState(status: SpeechPackStatus.active));
    final notice = call.notices.first;
    await Future<void>.delayed(Duration.zero);
    packs.add(pack);
    expect(await notice, contains('Call VOICE'));
    expect(call.state.active, isFalse);
    verifyNever(launch);
  });

  test('one voice participant across sessions, even in text mode', () async {
    final other = coordinator();
    final opening = call.open(textOnly: true);
    expect(call.open(), same(opening));
    expect(await opening, isA<CommandRan>());
    expect(focus, id);
    expect(await call.open(), isA<CommandRejected>());
    expect(await other.open(), isA<CommandRejected>());
    verifyNever(() => speech.open(any()));
    await call.close();
    expect(focus, primaryAgentSessionId);
    expect(await other.open(), isA<CommandRan>());
    await other.dispose();
  });

  test(
    'shutdown waits for late acquisition and releases the slot last',
    () async {
      final device = Completer<SpeechOpenResult>();
      final starting = Completer<void>();
      when(() => speech.open(any())).thenAnswer((_) {
        starting.complete();
        return device.future;
      });
      final opening = call.open();
      await starting.future;
      final closing = call.close();
      expect(call.close(), same(closing));
      expect(call.state.phase, VoicePhase.ending);
      final other = coordinator();
      expect(await other.open(), isA<CommandRejected>());
      device.complete(const SpeechOpened());
      await closing;
      expect(await opening, isA<CommandRejected>());
      verify(agents.closeVoice).called(1);
      verify(speech.close).called(1);
      expect(call.state.active, isFalse);
      await other.dispose();
    },
  );

  test('capacity rejection and replacement leave no call behind', () async {
    available = false;
    expect(await call.open(), isA<CommandRejected>());
    available = true;
    when(launch).thenAnswer((_) async => const SubagentRejected('Full'));
    expect((await call.open() as CommandRejected).reason, 'Full');
    expect(call.state.active, isFalse);
    verifyNever(() => speech.open(any()));
    expect(slot.acquire(Object()), isTrue);
  });

  test('voice transcripts and updates never steal typing focus', () async {
    await call.open();
    expect(call.state.phase, VoicePhase.listening);
    audio
      ..add(const SpeechOnset(1, 1, 1))
      ..add(const SpeechPartial(1, 1, 1, 'Hi'));
    expect(call.state.partial, 'Hi');
    focus = 'worker';
    audio.add(const SpeechFinal(1, 1, 1, ' Hi there '));
    verifyInOrder([
      () => agents.holdVoiceUpdates(id, hold: true),
      () => agents.submitTo(id, 'Hi there'),
      () => agents.holdVoiceUpdates(id, hold: false),
    ]);
    expect(call.state.partial, isEmpty);
    await call.close();
    expect(focus, 'worker');
  });

  test(
    'queued announcements wait for actual playback, including on mute',
    () async {
      await call.open();
      reply('Here is my answer');
      audio.add(const PlaybackStarted(1, 1));
      expect(call.state.speaking, isTrue);
      reply('The tests passed');
      verifyNever(() => speech.speak(2, any()));
      await call.toggleMicrophone();
      expect(call.state.muted, isTrue);
      expect(call.state.speaking, isTrue);
      audio.add(const PlaybackFinished(1, 1));
      verify(() => speech.speak(2, 'The tests passed')).called(1);
      await call.toggleMicrophone();
      expect(call.state.muted, isFalse);
    },
  );

  test(
    'speech onset stops only the matching reply and drops its backlog',
    () async {
      await call.open();
      reply('First');
      reply('Queued');
      audio
        ..add(const PlaybackStarted(1, 1))
        ..add(const SpeechOnset(1, 1, 1))
        ..add(const PlaybackFinished(1, 1))
        ..add(const SpeechFinal(1, 1, 1, 'Next'));
      verify(() => speech.interrupt(1)).called(1);
      verifyNever(() => speech.speak(any(), 'Queued'));
      verifyNever(() => agents.cancelTurn(primaryAgentSessionId));
      expect(call.state.speaking, isFalse);
      reply('Next answer');
      verify(() => speech.speak(2, 'Next answer')).called(1);
    },
  );

  test(
    'generation stops without synthesizing its interrupted prefix',
    () async {
      await call.open();
      turns.add(const TurnText('prefix'));
      audio.add(const SpeechOnset(1, 1, 1));
      verify(() => agents.cancelTurn(id)).called(1);
      turns.add(const TurnStopped());
      verifyNever(() => speech.speak(any(), any()));
    },
  );

  test('muting clears input and device recovery preserves mute', () async {
    await call.open();
    audio
      ..add(const MicLevel(1, 1, 0.5))
      ..add(const SpeechPartial(1, 1, 1, 'Hi'));
    expect(call.state.level, 0.5);
    await call.toggleMicrophone();
    expect(call.state.level, 0);
    expect(call.state.partial, isEmpty);
    audio.add(const SpeechUnavailable(1, 'device'));
    expect(call.state.phase, VoicePhase.textOnly);
    expect(call.state.message, 'device');
    await call.retryAudio();
    expect(call.state.muted, isTrue);
    verify(() => speech.open(any(), muted: true)).called(1);
    verify(launch).called(1);
  });

  test(
    'talk mode waits for mute before playing and mutes after a final',
    () async {
      when(
        () => speech.open(any()),
      ).thenAnswer((_) async => const SpeechOpened(handsFree: false));
      await call.open();
      expect(call.state.muted, isTrue);
      await call.toggleMicrophone();
      reply('News');
      verifyNever(() => speech.speak(any(), any()));
      audio.add(const SpeechFinal(1, 1, 1, 'Hi'));
      await Future<void>.delayed(Duration.zero);
      expect(call.state.muted, isTrue);
      verify(() => speech.speak(1, 'News')).called(1);
    },
  );
}
