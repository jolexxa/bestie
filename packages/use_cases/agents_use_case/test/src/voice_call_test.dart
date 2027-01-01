import 'dart:async';

import 'package:agent_repository/agent_repository.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart'
    show AgentRuntime;
import 'package:agents_use_case/agents_use_case.dart';
import 'package:asset_download_repository/asset_download_repository.dart';
import 'package:cancellation/cancellation.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:config_repository/testing.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:fake_async/fake_async.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:provider_protocol/provider_protocol.dart';
import 'package:provider_repository/provider_repository.dart';
import 'package:rxdart/rxdart.dart';
import 'package:sound_effects_repository/sound_effects_repository.dart';
import 'package:speech_repository/speech_repository.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

import '../helpers/sound_effects.dart';

class _Agents extends Mock implements AgentRepository {}

class _Providers extends Mock implements ProviderRepository {}

class _Runtime extends Mock implements AgentRuntime {}

class _Speech extends Mock implements SpeechSession {}

class _SpeechRepository extends Mock implements SpeechRepository {}

class _Playback extends Mock implements SoundPlayback {}

class _Downloads extends Mock implements AssetDownloadRepository {}

const pack = SpeechPackState(
  status: SpeechPackStatus.ready,
);

void main() {
  late _Agents agents;
  late _Providers providers;
  final keys = ChatConfigKeys.defaults(defaultSystemPrompt: '');
  late FakeConfigRepository config;
  late VoiceSelection selection;
  late _Downloads downloads;
  late _Speech speech;
  late _SpeechRepository repository;
  late SoundEffectsRepository effects;
  late StreamController<SpeechEvent> audio;
  late StreamController<SessionTurnEvent> turns;
  late StreamController<AgentSessionId> revocations;
  late bool inTurn;
  late int sequence;
  late BehaviorSubject<SpeechPackState> packs;
  late VoiceCallCoordinator call;
  late VoiceCallSlot slot;
  late List<AgentSessionId> navigation;
  const id = 'voice1';
  VoiceCallCoordinator coordinator() {
    final call = VoiceSupport.interactive(
      speech: repository,
      effects: effects,
      downloads: downloads,
      slot: slot,
      prompt: 'talk',
      tools: voiceAgentToolDefinitions,
    ).attach(agents, providers, selection)!;
    call.navigation.map((request) => request.target).listen(navigation.add);
    return call;
  }

  Future<SubagentStartResult> launch() => agents.openVoice(
    systemPrompt: 'talk',
    tools: voiceAgentToolDefinitions,
    reasoningMode: 'auto',
  );

  void startReply() {
    sequence++;
    inTurn = true;
  }

  void emit(TurnEvent event) {
    turns.add(SessionTurnEvent(sequence, event));
    if (event is TurnEnded) {
      inTurn = false;
    }
  }

  void reply(String text) {
    startReply();
    emit(TurnText(text));
    emit(const TurnFinished());
  }

  setUpAll(() {
    registerFallbackValue(const SpeechOutput(voice: 'voice'));
    registerSoundFallbacks();
    registerFallbackValue(Duration.zero);
    registerFallbackValue(
      const SpeechModels(
        asr: 'asr',
        tts: 'tts',
        voice: 'voice',
      ),
    );
  });

  setUp(() {
    config = FakeConfigRepository();
    selection = VoiceSelection(
      config,
      voice: keys.voice.global,
      speed: keys.speechSpeed.global,
    );
    navigation = [];
    agents = _Agents();
    providers = _Providers();
    downloads = _Downloads();
    speech = _Speech();
    repository = _SpeechRepository();
    effects = mutedEffects();
    when(repository.acquire).thenReturn(SpeechAcquired(speech));
    turns = StreamController.broadcast(sync: true);
    audio = StreamController.broadcast(sync: true);
    packs = BehaviorSubject.seeded(pack);
    slot = VoiceCallSlot();
    sequence = 0;
    inTurn = false;
    revocations = StreamController.broadcast(sync: true);
    addTearDown(revocations.close);
    when(() => agents.revokedVoice).thenAnswer((_) => revocations.stream);
    when(() => agents.voiceReservationId).thenReturn(id);
    when(() => agents.voiceSessionId).thenReturn(id);
    when(() => agents.voiceReady(id)).thenAnswer((_) async => true);
    when(() => agents.voiceFeed(id)).thenAnswer(
      (_) => VoiceTurnFeed(sequence, turns.stream, inTurn: inTurn),
    );
    when(
      () => providers.statusStream,
    ).thenAnswer((_) => Stream.value(providers.status));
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
    when(
      downloads.acquireSpeechPack,
    ).thenAnswer(
      (_) async => SpeechPackInUse(
        asr: 'asr',
        tts: 'tts',
        voices: 'voices',
        release: () async {},
      ),
    );
    when(
      downloads.hasSpeechPackFiles,
    ).thenAnswer((_) async => packs.value.status == SpeechPackStatus.ready);
    when(launch).thenAnswer((_) async => const SubagentStarted(id));
    when(
      () => agents.closeVoice(releasing: any(named: 'releasing')),
    ).thenAnswer((_) async {});
    when(
      () => agents.submitTo(id, any(), origin: MessageOrigin.spoken),
    ).thenReturn(true);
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
      () => speech.speak(any(), any(), output: any(named: 'output')),
    ).thenAnswer((_) async => const SpeechQueued());
    when(speech.close).thenAnswer((_) async => const SpeechClosed());
    call = coordinator();
  });

  tearDown(() async {
    await call.dispose();
    await config.dispose();
    await audio.close();
    await turns.close();
    await packs.close();
  });

  test('first call offers setup without opening a session or device', () async {
    packs.add(const SpeechPackState(status: SpeechPackStatus.absent));
    final setup =
        await VoiceCommands(call, providers, selection).open()
            as CommandShowPane;
    final content = await setup.pane.content('').first;
    expect(content.rows.first.label, 'Download and install');
    expect(content.rows.map((r) => r.label), contains('Sources and terms'));
    expect(call.state.active, isFalse);
    verifyNever(launch);
    verifyNever(downloads.downloadSpeechPack);
    verifyNever(downloads.acquireSpeechPack);
    verifyNever(() => speech.open(any()));
    verifyZeroInteractions(effects);
  });

  test('completion is a notification and never opens the microphone', () async {
    packs.add(const SpeechPackState(status: SpeechPackStatus.active));
    final notice = VoiceCommands(call, providers, selection).notices.first;
    await Future<void>.delayed(Duration.zero);
    packs.add(pack);
    expect(await notice, contains('Call VOICE'));
    expect(call.state.active, isFalse);
    verifyNever(launch);
    verifyZeroInteractions(effects);
  });

  group('call sounds', () {
    const fade = Duration(milliseconds: 80);

    Future<PlayResult> play(SoundEffect sound, {bool loop = false}) =>
        effects.playSound(
          sound,
          loop: loop,
          cancellation: any(named: 'cancellation'),
        );

    _Playback track({Future<SoundCompletion>? done}) {
      final playback = _Playback();
      final completion = done ?? Completer<SoundCompletion>().future;
      when(() => playback.done).thenAnswer((_) => completion);
      when(() => playback.stop(fade: any(named: 'fade'))).thenAnswer(
        (_) async => PlaybackControlResult.applied,
      );
      return playback;
    }

    _Playback accept(
      SoundEffect sound, {
      bool loop = false,
      Future<SoundCompletion>? done,
    }) {
      final playback = track(done: done);
      when(() => play(sound, loop: loop)).thenAnswer(
        (_) async => SoundStarted(playback),
      );
      return playback;
    }

    test(
      'calls ring while first-use verification keeps the mic closed',
      () async {
        final checking = Completer<SpeechPackAccess>();
        when(downloads.acquireSpeechPack).thenAnswer((_) => checking.future);
        final finished = Completer<SoundCompletion>();
        accept(callStartSound, done: finished.future);
        final ring = accept(callRingSound, loop: true);
        final opening = call.start();
        expect(await opening.admitted, isA<VoiceOpened>());
        await pumpEventQueue();
        expect(call.state.phase, VoicePhase.connecting);
        expect(call.state.id, id);
        verifyInOrder([
          downloads.hasSpeechPackFiles,
          () => play(callStartSound),
          downloads.acquireSpeechPack,
        ]);
        finished.complete(SoundCompletion.finished);
        await pumpEventQueue();
        verify(() => play(callRingSound, loop: true)).called(1);
        verifyNever(repository.acquire);
        verifyNever(() => speech.open(any()));

        checking.complete(const SpeechPackRefused('Verification failed.'));
        expect(await opening.opened, isA<VoiceOpened>());
        expect(call.state.phase, VoicePhase.textOnly);
        expect(call.state.message, 'Verification failed.');
        verifyInOrder([
          () => ring.stop(fade: fade),
          () => play(callEndSound),
        ]);
        verifyNoMoreInteractions(effects);
        verifyNever(repository.acquire);
        verifyNever(() => speech.open(any()));
      },
    );

    test('ringing starts only after the opening sound finishes', () async {
      final device = Completer<SpeechOpenResult>();
      when(() => speech.open(any())).thenAnswer((_) => device.future);
      final finished = Completer<SoundCompletion>();
      final start = accept(callStartSound, done: finished.future);
      final ring = accept(callRingSound, loop: true);
      final ready = accept(callReadySound);
      final opening = call.start();
      await opening.admitted;
      verify(() => play(callStartSound)).called(1);
      verifyNoMoreInteractions(effects);
      finished.complete(SoundCompletion.finished);
      await pumpEventQueue();
      verifyNever(() => start.stop(fade: any(named: 'fade')));
      verify(() => play(callRingSound, loop: true)).called(1);
      verifyNoMoreInteractions(effects);
      device.complete(const SpeechOpened(handsFree: false));
      await opening.opened;
      expect(call.state.phase, VoicePhase.muted);
      expect(call.state.speaking, isFalse);
      verifyInOrder([
        () => ring.stop(fade: fade),
        () => play(callReadySound),
      ]);
      await call.open();
      await call.close();
      await call.close();
      verifyInOrder([
        () => ready.stop(fade: fade),
        () => play(callEndSound),
      ]);
      verifyNoMoreInteractions(effects);
    });

    test('hangup revokes an open Talk microphone before the end cue', () async {
      when(
        () => speech.open(any()),
      ).thenAnswer((_) async => const SpeechOpened(handsFree: false));
      await call.open();
      await call.toggleMicrophone();
      expect(call.state.muted, isFalse);
      await call.close();
      verifyInOrder([
        speech.close,
        () => play(callEndSound),
      ]);
    });

    test('a late completion cannot restart ringing on a live call', () async {
      final finished = Completer<SoundCompletion>();
      final start = accept(callStartSound, done: finished.future);
      final stopping = Completer<PlaybackControlResult>();
      when(() => start.stop(fade: fade)).thenAnswer((_) => stopping.future);
      await call.open();
      verifyInOrder([
        () => play(callStartSound),
        () => start.stop(fade: fade),
        () => play(callReadySound),
      ]);
      stopping.complete(PlaybackControlResult.applied);
      finished.complete(SoundCompletion.finished);
      await pumpEventQueue();
      verifyNoMoreInteractions(effects);
    });

    test('a missing opening clip still allows ringing', () async {
      final device = Completer<SpeechOpenResult>();
      when(() => speech.open(any())).thenAnswer((_) => device.future);
      when(() => play(callStartSound)).thenAnswer(
        (_) async => const SoundSkipped(SoundIssue.missing),
      );
      final opening = call.open();
      await pumpEventQueue();
      verifyInOrder([
        () => play(callStartSound),
        () => play(callRingSound, loop: true),
      ]);
      device.complete(const MicrophoneBlocked());
      await opening;
      await call.close();
      expect(call.state.active, isFalse);
      verify(() => play(callEndSound)).called(1);
      verifyNoMoreInteractions(effects);
    });

    test('stopping a sound cannot begin another one', () async {
      final device = Completer<SpeechOpenResult>();
      when(() => speech.open(any())).thenAnswer((_) => device.future);
      accept(callStartSound, done: Future.value(SoundCompletion.stopped));
      final opening = call.open();
      await pumpEventQueue();
      verify(() => play(callStartSound)).called(1);
      verifyNoMoreInteractions(effects);
      device.complete(const SpeechOpened());
      await opening;
      verify(() => play(callReadySound)).called(1);
    });

    test('hangup withdraws pending sounds and stops a late handle', () async {
      final launchResult = Completer<SubagentStartResult>();
      when(launch).thenAnswer((_) => launchResult.future);
      final pending = Completer<PlayResult>();
      when(() => play(callStartSound)).thenAnswer((_) => pending.future);
      final opening = call.start();
      await opening.admitted;
      final cancellation =
          verify(
                () => effects.playSound(
                  callStartSound,
                  cancellation: captureAny(named: 'cancellation'),
                ),
              ).captured.single
              as CancellationToken;
      expect(cancellation.isCancellationRequested, isFalse);
      final closing = call.close();
      expect(cancellation.isCancellationRequested, isTrue);
      launchResult.complete(const SubagentStarted(id));
      await closing;
      verify(() => play(callEndSound)).called(1);
      final stale = track();
      pending.complete(SoundStarted(stale));
      await pumpEventQueue();
      verify(stale.stop).called(1);
      verifyNoMoreInteractions(effects);
    });

    test('every admitted attempt ends once, including a retry', () async {
      await call.open(VoiceMode.text);
      packs.add(const SpeechPackState(status: SpeechPackStatus.absent));
      await call.retryAudio();
      verifyZeroInteractions(effects);
      packs.add(pack);
      final end = accept(callEndSound);
      when(repository.acquire).thenReturn(const SpeechRefused('busy'));
      await call.retryAudio();
      expect(call.state.phase, VoicePhase.textOnly);
      verifyInOrder([
        () => play(callStartSound),
        () => play(callEndSound),
      ]);
      when(repository.acquire).thenReturn(SpeechAcquired(speech));
      await call.retryAudio();
      audio.add(const SpeechUnavailable(1, 'device lost'));
      await call.close();
      verifyInOrder([
        end.stop,
        () => play(callStartSound),
        () => play(callReadySound),
        () => play(callEndSound),
      ]);
      verifyNoMoreInteractions(effects);
    });

    test(
      'history replacement ends the attempt and shutdown is silent',
      () async {
        final end = accept(callEndSound);
        await call.open();
        await call.sessionChanged(SessionAvailability.suspended);
        await call.sessionChanged(SessionAvailability.available);
        final ready = accept(callReadySound);
        await call.open();
        await call.sessionChanged(SessionAvailability.closing);
        verifyInOrder([
          () => play(callStartSound),
          () => play(callReadySound),
          () => play(callEndSound),
          end.stop,
          () => play(callStartSound),
          () => play(callReadySound),
          ready.stop,
        ]);
        verifyNoMoreInteractions(effects);
      },
    );

    test('rejection after admission closes the sound sequence', () async {
      when(launch).thenAnswer((_) async => const SubagentRejected('Full'));
      expect(await call.open(), isA<VoiceRejected>());
      verifyInOrder([
        () => play(callStartSound),
        () => play(callEndSound),
      ]);
      verifyNoMoreInteractions(effects);
    });
  });

  test(
    'successful calls name the opened endpoints, models and voice locally',
    () async {
      when(() => speech.open(any())).thenAnswer(
        (_) async => const SpeechOpened(
          inputName: 'G735 [Headset]',
          outputName: 'AirPods',
        ),
      );
      await call.open();
      final note =
          verify(() => agents.addVoiceNotice(id, captureAny())).captured.single
              as String;
      expect(note, startsWith('**Call started**'));
      expect(note, contains('Mic `G735 [Headset]`'));
      expect(note, contains('Output `AirPods`'));
      expect(note, contains('Nemotron 0.6B recognizes speech'));
      expect(note, contains('Phonon 31M speaks as Tilly (UK)'));
      expect(note, contains('on your CPU'));
      expect(note, contains('Hands-free with Sonora AEC3 echo cancellation'));
      verifyNever(
        () => agents.submitTo(id, any(), origin: MessageOrigin.spoken),
      );
      verifyNever(
        () => speech.speak(any(), any(), output: any(named: 'output')),
      );
      await call.close();

      selection.choose(SpeechVoice.grubTheOgre);
      when(() => speech.open(any())).thenAnswer(
        (_) async => const SpeechOpened(
          inputName: 'Built-in Microphone',
          handsFree: false,
        ),
      );
      await call.open();
      final second =
          verify(() => agents.addVoiceNotice(id, captureAny())).captured.single
              as String;
      expect(second, contains('Built-in Microphone'));
      expect(second, contains('Output system default'));
      expect(second, contains('Grub the Ogre'));
      expect(second, contains('Echo cancellation is unavailable. Press F8'));
      expect(second, isNot(contains('Hands-free')));
      expect(second, isNot(contains('AirPods')));
    },
  );

  test(
    'audio labels are bounded literal text, including backticks and emoji',
    () async {
      when(() => speech.open(any())).thenAnswer(
        (_) async => SpeechOpened(
          inputName: '`[headset](url)`',
          outputName: '🎧' * 70,
        ),
      );
      await call.open();
      final note =
          verify(() => agents.addVoiceNotice(id, captureAny())).captured.single
              as String;
      expect(note, contains('Mic `’[headset](url)’`'));
      expect(note, contains('Output `${'🎧' * 47}…`'));
      expect(note, isNot(contains('�')));
    },
  );

  test('a text-only call identifies the route only once audio opens', () async {
    await call.open(VoiceMode.text);
    verify(
      () => agents.addVoiceNotice(id, any(that: contains('Text-only'))),
    ).called(1);
    when(
      () => speech.open(any()),
    ).thenAnswer((_) async => const SpeechOpenFailed('private failure'));
    await call.retryAudio();
    final failure =
        verify(() => agents.addVoiceNotice(id, captureAny())).captured.single
            as String;
    expect(failure, contains('Audio unavailable'));
    expect(failure, isNot(contains('private failure')));
    expect(failure, isNot(contains('Hands-free')));
    when(
      () => speech.open(any()),
    ).thenAnswer((_) async => const SpeechOpened());
    await call.retryAudio();
    final connected =
        verify(() => agents.addVoiceNotice(id, captureAny())).captured.single
            as String;
    expect(connected, startsWith('**Audio connected**'));
    expect(connected, contains('Mic system default'));
  });

  test('one voice participant across sessions, even in text mode', () async {
    final other = coordinator();
    final opening = call.open(VoiceMode.text);
    expect(call.open(), same(opening));
    expect(await opening, isA<VoiceOpened>());
    expect(navigation.single, id);
    expect(await call.open(), isA<VoiceOpened>());
    expect(navigation, [id, id]);
    verify(launch).called(1);
    expect(await other.open(), isA<VoiceBusy>());
    verifyNever(() => speech.open(any()));
    await call.close();
    expect(navigation, [id, id]);
    expect(await other.open(), isA<VoiceOpened>());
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
      expect(call.state.phase, VoicePhase.connecting);
      expect(call.state.id, id);
      expect(navigation.single, id);
      final closing = call.close();
      expect(call.close(), same(closing));
      expect(call.state.phase, VoicePhase.ending);
      final other = coordinator();
      expect(await other.open(), isA<VoiceBusy>());
      device.complete(const SpeechOpened());
      await closing;
      expect(await opening, isA<VoiceRejected>());
      verify(
        () => agents.closeVoice(releasing: any(named: 'releasing')),
      ).called(1);
      verify(speech.close).called(1);
      verifyNever(() => agents.addVoiceNotice(id, any()));
      expect(call.state.active, isFalse);
      await other.dispose();
    },
  );

  test('capacity rejection and replacement leave no call behind', () async {
    await call.sessionChanged(SessionAvailability.suspended);
    expect(await call.open(), isA<VoiceRejected>());
    await call.sessionChanged(SessionAvailability.available);
    when(launch).thenAnswer((_) async => const SubagentRejected('Full'));
    expect((await call.open() as VoiceRejected).reason, 'Full');
    expect(call.state.active, isFalse);
    verifyNever(() => speech.open(any()));
    expect(slot.acquire(), isNotNull);
  });

  test('an admitted command closes before the agent is created', () async {
    final participant = Completer<SubagentStartResult>();
    when(launch).thenAnswer((_) => participant.future);
    final commands = VoiceCommands(call, providers, selection);
    final notice = commands.notices.first;
    final command = commands.open();
    final start = call.start();
    expect(await command, isA<CommandRan>());
    expect(call.state.phase, VoicePhase.connecting);
    expect(call.state.id, id);
    expect(call.start(), same(start));
    expect(call.open(), same(start.opened));
    when(() => agents.voiceSessionId).thenReturn(null);
    call.show();
    expect(navigation, isEmpty);
    verifyNever(downloads.acquireSpeechPack);
    participant.complete(const SubagentRejected('At capacity'));
    expect((await start.opened as VoiceRejected).reason, 'At capacity');
    expect(await notice, 'At capacity');
    expect(call.state.active, isFalse);
    expect(slot.acquire(), isNotNull);
    verify(launch).called(1);
  });

  test('a lost participant is reported after the palette closes', () async {
    when(() => agents.voiceReady(id)).thenAnswer((_) async => false);
    final opening = call.start();
    expect(await opening.admitted, isA<VoiceOpened>());
    expect(await opening.opened, isA<VoiceRejected>());
    expect(call.state.message, contains('disconnected'));
    expect(navigation, isEmpty);
    verifyNever(repository.acquire);
  });

  test('a displaced call stops capture before the device drains', () async {
    final stopped = Completer<SpeechCloseResult>();
    when(speech.close).thenAnswer((_) => stopped.future);
    await call.open();
    audio.add(const SpeechOnset(1, 1, 1));
    revocations.add('previous-call');
    expect(call.state.phase, VoicePhase.listening);
    final navigationRequest = call.navigation.first;
    revocations.add(id);
    final request = await navigationRequest;
    expect(request.appliesTo('worker'), isFalse);
    expect(request.appliesTo(id), isTrue);
    expect(call.state.phase, VoicePhase.ending);
    expect(navigation, [id, primaryAgentSessionId]);
    expect(slot.acquire(), isNull);
    expect(audio.hasListener, isFalse);
    expect(turns.hasListener, isFalse);
    stopped.complete(const SpeechClosed());
    await call.close();
    expect(call.state.active, isFalse);
    verifyNever(() => agents.holdVoiceUpdates(id, hold: false));
  });

  test(
    'a revoked connection cannot focus a participant after admission',
    () async {
      final pending = Completer<SubagentStartResult>();
      when(launch).thenAnswer((_) => pending.future);
      final opening = call.start();
      await opening.admitted;
      revocations.add(id);
      pending.complete(const SubagentStarted(id));
      expect(await opening.opened, isA<VoiceRejected>());
      await call.close();
      expect(navigation, [primaryAgentSessionId]);
      verifyNever(repository.acquire);
    },
  );

  test('a stale audio attachment cannot interrupt a replacement', () async {
    await call.open();
    when(() => agents.voiceFeed(id)).thenReturn(null);
    await call.interrupt();
    verifyNever(() => agents.cancelTurn(id));
  });

  test('hangup during admission cannot focus a late participant', () async {
    final participant = Completer<SubagentStartResult>();
    when(launch).thenAnswer((_) => participant.future);
    final opening = call.start();
    expect(await opening.admitted, isA<VoiceOpened>());
    final closing = call.close();
    expect(call.state.phase, VoicePhase.ending);
    expect(slot.acquire(), isNull);
    participant.complete(const SubagentStarted(id));
    await closing;
    expect(await opening.opened, isA<VoiceRejected>());
    expect(navigation, isEmpty);
    expect(call.state.active, isFalse);
    expect(call.state.message, isNull);
    verifyNever(downloads.acquireSpeechPack);
    verify(
      () => agents.closeVoice(releasing: any(named: 'releasing')),
    ).called(1);
    expect(slot.acquire(), isNotNull);
  });

  test(
    'opening focuses VOICE once and transcripts leave focus alone',
    () async {
      await call.open();
      expect(call.state.phase, VoicePhase.listening);
      expect(navigation.single, id);
      audio
        ..add(const SpeechOnset(1, 1, 1))
        ..add(const SpeechPartial(1, 1, 1, 'Hi'));
      expect(call.state.partial, 'Hi');
      expect(navigation, hasLength(1));
      audio.add(const SpeechFinal(1, 1, 1, ' Hi there '));
      verifyInOrder([
        () => agents.holdVoiceUpdates(id, hold: true),
        () => agents.submitTo(id, 'Hi there', origin: MessageOrigin.spoken),
        () => agents.holdVoiceUpdates(id, hold: false),
      ]);
      expect(call.state.partial, isEmpty);
      await call.close();
      expect(navigation, [id]);
    },
  );

  test('a call keeps listening after a short first transcript', () async {
    await call.open();
    audio
      ..add(const SpeechOnset(1, 1, 1))
      ..add(const SpeechFinal(1, 1, 1, 'Hello'))
      ..add(const SpeechOnset(1, 1, 2))
      ..add(const SpeechFinal(1, 1, 2, 'Can you hear me?'));
    verifyInOrder([
      () => agents.submitTo(id, 'Hello', origin: MessageOrigin.spoken),
      () =>
          agents.submitTo(id, 'Can you hear me?', origin: MessageOrigin.spoken),
    ]);
    expect(call.state.phase, VoicePhase.listening);
    verifyNever(() => speech.setMuted(muted: true));
    expect(navigation, hasLength(1));
  });

  test(
    'an audio gap clears the draft, releases updates and keeps the call',
    () async {
      await call.open();
      audio
        ..add(const SpeechOnset(1, 1, 1))
        ..add(const SpeechPartial(1, 1, 1, 'delete'))
        ..add(const CaptureInterrupted(1, 1, 1))
        ..add(const MicLevel(1, 1, .004));
      expect(call.state.phase, VoicePhase.listening);
      expect(call.state.message, contains('Missed audio'));
      expect(call.state.partial, isEmpty);
      expect(call.state.level, .004);
      verifyInOrder([
        () => agents.holdVoiceUpdates(id, hold: true),
        () => agents.holdVoiceUpdates(id, hold: false),
      ]);
      verifyNever(
        () => agents.submitTo(any(), any(), origin: MessageOrigin.spoken),
      );
      verifyNever(speech.close);
      audio
        ..add(const CaptureResumed(1, 1))
        ..add(const MicLevel(1, 1, .01));
      expect(call.state.message, contains('Please repeat'));
      audio.add(const SpeechOnset(1, 1, 2));
      expect(call.state.message, isNull);
      audio.add(const SpeechFinal(1, 1, 2, 'fresh request'));
      verify(
        () =>
            agents.submitTo(id, 'fresh request', origin: MessageOrigin.spoken),
      ).called(1);
    },
  );

  test('recovery hints expire and cannot reopen a muted microphone', () async {
    await call.open();
    audio
      ..add(const CaptureInterrupted(1, 1, 0))
      ..add(const CaptureResumed(1, 1));
    for (var i = 0; i < 50; i++) {
      audio.add(const MicLevel(1, 1, .004));
    }
    expect(call.state.message, isNull);
    audio.add(const CaptureInterrupted(1, 1, 0));
    await call.toggleMicrophone();
    audio.add(const CaptureResumed(1, 1));
    expect(call.state.phase, VoicePhase.muted);
    expect(call.state.message, isNull);
  });

  test('VOICE speaks formatted numbers without changing the reply', () async {
    await call.open();
    const original = 'PR #6 passed **98.5%** of the tests.';
    const answer = TurnText(original);
    startReply();
    emit(answer);
    emit(const TurnFinished());
    verify(
      () => speech.speak(
        1,
        'P R number six passed ninety eight point five percent of the tests.',
        output: any(named: 'output'),
      ),
    ).called(1);
    expect(answer.text, original);
  });

  test(
    'voice and speed apply to the next queued reply without reopening',
    () async {
      await call.open();
      final tilly = p.join('voices', '4rdlkbxRv4m3UQTW.safetensors');
      final grub = p.join('voices', 'cYtsRSxV5q9IMehn.safetensors');
      final models =
          verify(() => speech.open(captureAny())).captured.single
              as SpeechModels;
      expect(models.asr, 'asr');
      expect(models.tts, 'tts');
      expect(models.voice, tilly);
      reply('First');
      audio.add(const PlaybackStarted(1, 1));
      reply('Second');
      final first =
          verify(
                () => speech.speak(
                  1,
                  'First',
                  output: captureAny(named: 'output'),
                ),
              ).captured.single
              as SpeechOutput;
      expect(first.voice, tilly);
      expect(first.speed, 1);
      selection
        ..choose(SpeechVoice.grubTheOgre)
        ..setSpeed(2);
      expect(call.state.speaking, isTrue);
      verifyNever(() => speech.interrupt(any()));
      verifyNever(() => speech.speak(2, any(), output: any(named: 'output')));
      audio.add(const PlaybackFinished(1, 1));
      final second =
          verify(
                () => speech.speak(
                  2,
                  'Second',
                  output: captureAny(named: 'output'),
                ),
              ).captured.single
              as SpeechOutput;
      expect(second.voice, grub);
      expect(second.speed, 2);
      expect(first.speed, 1);
      verifyNever(() => speech.open(any()));
      verifyNever(speech.close);
    },
  );

  test('a code-only reply does not block the next spoken answer', () async {
    await call.open();
    reply('~~~dart\nprint(42);\n~~~');
    verifyNever(() => speech.speak(any(), any(), output: any(named: 'output')));
    reply('Finished.');
    verify(
      () => speech.speak(1, 'Finished.', output: any(named: 'output')),
    ).called(1);
  });

  test(
    'explicit mic denial leaves actionable guidance in the transcript',
    () async {
      when(
        () => speech.open(any()),
      ).thenAnswer((_) async => const MicrophoneBlocked());
      await call.open();
      expect(call.state.phase, VoicePhase.textOnly);
      expect(call.state.message, contains('Mic blocked'));
      final notice =
          verify(() => agents.addVoiceNotice(id, captureAny())).captured.single
              as String;
      expect(notice, contains('terminal or editor'));
      expect(notice, contains('Retry voice audio'));
      expect(notice, isNot(contains('Hands-free')));
    },
  );

  test(
    'noise alone shows no transcript hint and releases watches promptly',
    () {
      fakeAsync((clock) {
        unawaited(call.open());
        clock.flushMicrotasks();
        audio.add(const SpeechOnset(1, 1, 1));
        for (var i = 0; i < 20; i++) {
          audio.add(const MicLevel(1, 1, .04));
          clock.elapse(const Duration(milliseconds: 100));
          expect(call.state.message, isNull);
        }
        verifyInOrder([
          () => agents.holdVoiceUpdates(id, hold: true),
          () => agents.holdVoiceUpdates(id, hold: false),
        ]);
        audio.add(const SpeechDelayed(1, 1, 1));
        expect(call.state.message, isNull);
        verifyNever(() => agents.holdVoiceUpdates(id, hold: true));
        verifyNever(() => agents.cancelTurn(any()));
      });
    },
  );

  test(
    'a delayed first word shows progress instead of a mic warning',
    () async {
      await call.open();
      audio.add(const SpeechOnset(1, 1, 1));
      for (var i = 0; i < 10; i++) {
        audio.add(const MicLevel(1, 1, 0));
      }
      expect(call.state.message, isNull);
      audio.add(const SpeechDelayed(1, 1, 1));
      expect(call.state.message, 'Transcribing…');
      for (var i = 0; i < 30; i++) {
        audio.add(const MicLevel(1, 1, 0));
        expect(call.state.message, 'Transcribing…');
      }
      audio
        ..add(const SpeechConfirmed(1, 1, 1))
        ..add(const SpeechPartial(1, 1, 1, 'Please'))
        ..add(const SpeechDelayed(1, 1, 1));
      expect(call.state.partial, 'Please');
      expect(call.state.message, isNull);
      audio.add(const MicLevel(1, 1, 0));
      expect(call.state.message, isNull);
      audio
        ..add(const SpeechFinal(1, 1, 1, 'Please say hello'))
        ..add(const MicLevel(1, 1, 0));
      expect(call.state.partial, isEmpty);
      expect(call.state.message, isNull);
      verify(
        () => agents.submitTo(
          id,
          'Please say hello',
          origin: MessageOrigin.spoken,
        ),
      ).called(1);
    },
  );

  test('a silent microphone has a recoverable signal hint', () async {
    await call.open();
    for (var i = 0; i < 29; i++) {
      audio.add(const MicLevel(1, 1, 0));
    }
    expect(call.state.message, isNull);
    audio.add(const MicLevel(1, 1, 0));
    expect(call.state.message, contains('No mic signal'));
    expect(call.state.message, contains('terminal or editor'));
    audio
      ..add(const MicLevel(1, 1, .004))
      ..add(const MicLevel(1, 1, .02));
    expect(call.state.message, isNull);
    expect(call.state.previousLevel, .004);
    expect(call.state.level, .02);
    await call.toggleMicrophone();
    expect(call.state.previousLevel, 0);
    expect(call.state.level, 0);
    await call.toggleMicrophone();
    audio.add(const MicLevel(1, 3, 0));
    expect(call.state.message, isNull);
    verifyNever(
      () => agents.submitTo(any(), any(), origin: MessageOrigin.spoken),
    );
  });

  test(
    'queued announcements wait for actual playback, including on mute',
    () async {
      await call.open();
      reply('Here is my answer');
      audio.add(const PlaybackStarted(1, 1));
      expect(call.state.speaking, isTrue);
      reply('The tests passed');
      verifyNever(() => speech.speak(2, any(), output: any(named: 'output')));
      await call.toggleMicrophone();
      expect(call.state.muted, isTrue);
      expect(call.state.speaking, isTrue);
      audio.add(const PlaybackFinished(1, 1));
      verify(
        () => speech.speak(2, 'The tests passed', output: any(named: 'output')),
      ).called(1);
      await call.toggleMicrophone();
      expect(call.state.muted, isFalse);
    },
  );

  test(
    'unconfirmed activity cannot cancel inference or delay an answer',
    () async {
      await call.open();
      startReply();
      emit(const TurnText('Still '));
      audio
        ..add(const SpeechOnset(1, 1, 1))
        ..add(const SpeechProgress(1, 1, 1));
      emit(const TurnText('here.'));
      emit(const TurnFinished());
      verifyNever(() => agents.cancelTurn(any()));
      verify(
        () => speech.speak(1, 'Still here.', output: any(named: 'output')),
      ).called(1);
    },
  );

  test(
    'unconfirmed noise keeps the current and queued replies audible',
    () async {
      await call.open();
      reply('First');
      reply('Queued');
      audio
        ..add(const PlaybackStarted(1, 1))
        ..add(const SpeechOnset(1, 1, 1))
        ..add(const SpeechProgress(1, 1, 1));
      expect(call.state.speaking, isTrue);
      verifyNever(() => speech.interrupt(any()));
      audio.add(const PlaybackFinished(1, 1));
      verify(
        () => speech.speak(2, 'Queued', output: any(named: 'output')),
      ).called(1);
    },
  );

  test(
    'the first recognized word stops only the matching reply and its backlog',
    () async {
      await call.open();
      reply('First');
      reply('Queued');
      audio
        ..add(const PlaybackStarted(1, 1))
        ..add(const SpeechOnset(1, 1, 1))
        ..add(const SpeechConfirmed(1, 1, 1))
        ..add(const PlaybackInterrupted(1, 1))
        ..add(const SpeechPartial(1, 1, 1, 'Next'))
        ..add(const PlaybackFinished(1, 1))
        ..add(const SpeechFinal(1, 1, 1, 'Next'));
      verify(() => speech.interrupt(1)).called(1);
      verifyNever(
        () => speech.speak(any(), 'Queued', output: any(named: 'output')),
      );
      verifyNever(() => agents.cancelTurn(primaryAgentSessionId));
      expect(call.state.speaking, isFalse);
      reply('Next answer');
      verify(
        () => speech.speak(2, 'Next answer', output: any(named: 'output')),
      ).called(1);
    },
  );

  test(
    'generation stops without synthesizing its interrupted prefix',
    () async {
      await call.open();
      startReply();
      emit(const TurnText('prefix'));
      audio.add(const SpeechOnset(1, 1, 1));
      verifyNever(() => agents.cancelTurn(id));
      audio.add(const SpeechConfirmed(1, 1, 1));
      verify(() => agents.cancelTurn(id)).called(1);
      emit(const TurnStopped());
      verifyNever(
        () => speech.speak(any(), any(), output: any(named: 'output')),
      );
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
    final notices = verify(
      () => agents.addVoiceNotice(id, captureAny()),
    ).captured;
    expect(notices, [
      contains('Call started'),
      contains('Audio unavailable'),
      contains('Press F8 to unmute'),
    ]);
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
      verifyNever(
        () => speech.speak(any(), any(), output: any(named: 'output')),
      );
      audio.add(const SpeechFinal(1, 1, 1, 'Hi'));
      await Future<void>.delayed(Duration.zero);
      expect(call.state.muted, isTrue);
      verify(
        () => speech.speak(1, 'News', output: any(named: 'output')),
      ).called(1);
    },
  );

  test(
    'inspection leaves the slot free and rechecks ownership before opening',
    () async {
      final checking = Completer<bool>();
      when(downloads.hasSpeechPackFiles).thenAnswer((_) => checking.future);
      final opening = call.open();
      expect(call.open(), same(opening));
      final other = coordinator();
      addTearDown(other.dispose);
      expect(await other.open(VoiceMode.text), isA<VoiceOpened>());
      checking.complete(true);
      expect(await opening, isA<VoiceBusy>());
      verify(launch).called(1);
      verifyNever(repository.acquire);
    },
  );

  test(
    'cancelled checks cannot start calls and removal retains exclusive access',
    () async {
      final checking = Completer<bool>();
      when(downloads.hasSpeechPackFiles).thenAnswer((_) => checking.future);
      final opening = call.open();
      final closing = call.close();
      expect(await call.open(), isA<VoiceBusy>());
      expect((await call.removePack()).status, SpeechPackStatus.busy);
      checking.complete(true);
      await closing;
      expect(await opening, isA<VoiceRejected>());
      verifyNever(launch);
      verifyNever(() => agents.closeVoice(releasing: any(named: 'releasing')));
      final removing = Completer<SpeechPackState>();
      when(downloads.removeSpeechPack).thenAnswer((_) => removing.future);
      final removed = call.removePack();
      expect(await call.open(), isA<VoiceBusy>());
      removing.complete(const SpeechPackState(status: SpeechPackStatus.absent));
      expect((await removed).status, SpeechPackStatus.absent);
      final previous = slot.acquire()!..release();
      final current = slot.acquire()!;
      previous.release();
      expect(slot.acquire(), isNull);
      current.release();
      await call.sessionChanged(SessionAvailability.closing);
      await call.sessionChanged(SessionAvailability.available);
      expect(await call.open(), isA<VoiceRejected>());
      expect((await call.removePack()).status, SpeechPackStatus.busy);
    },
  );

  test(
    'a failed participant launch drains before releasing its lease',
    () async {
      when(launch).thenThrow(StateError('runtime unavailable'));
      final result = await call.open(VoiceMode.text);
      expect((result as VoiceRejected).reason, contains('runtime unavailable'));
      verify(
        () => agents.closeVoice(releasing: any(named: 'releasing')),
      ).called(1);
      verifyNever(repository.acquire);
      expect(slot.acquire(), isNotNull);
    },
  );

  test('a failed start or close cannot strand the call slot', () async {
    when(downloads.hasSpeechPackFiles).thenThrow(StateError('pack'));
    expect(await call.open(), isA<VoiceRejected>());
    when(downloads.hasSpeechPackFiles).thenAnswer((_) async => true);
    when(
      speech.close,
    ).thenAnswer((_) async => const SpeechCloseFailed('device'));
    expect(await call.open(), isA<VoiceOpened>());
    await call.close();
    expect(call.state.message, 'device');
    when(
      () => agents.closeVoice(releasing: any(named: 'releasing')),
    ).thenThrow(StateError('agent'));
    expect(await call.open(VoiceMode.text), isA<VoiceOpened>());
    await call.close();
    expect(call.state.message, contains('agent'));
    expect(slot.acquire(), isNotNull);
  });

  test(
    'hanging up drains a shared retry before allowing another call',
    () async {
      await call.open(VoiceMode.text);
      final checking = Completer<bool>();
      when(downloads.hasSpeechPackFiles).thenAnswer((_) => checking.future);
      final retry = call.retryAudio();
      expect(call.retryAudio(), same(retry));
      final closing = call.close();
      expect(slot.acquire(), isNull);
      checking.complete(true);
      await closing;
      verifyNever(() => speech.open(any()));
      expect(slot.acquire(), isNotNull);
    },
  );

  test(
    'a late first word takes priority even after the activity timed out',
    () {
      fakeAsync((clock) {
        unawaited(call.open());
        clock.flushMicrotasks();
        audio.add(const SpeechOnset(1, 1, 1));
        clock.elapse(const Duration(seconds: 8));
        reply('In progress');
        audio
          ..add(const PlaybackStarted(1, 1))
          ..add(const SpeechConfirmed(1, 1, 1))
          ..add(const SpeechFinal(1, 1, 1, 'No'));
        expect(call.state.speaking, isFalse);
        verifyInOrder([
          () => agents.holdVoiceUpdates(id, hold: true),
          () => agents.holdVoiceUpdates(id, hold: false),
          () => agents.holdVoiceUpdates(id, hold: true),
          () => speech.interrupt(1),
          () => agents.submitTo(id, 'No', origin: MessageOrigin.spoken),
          () => agents.holdVoiceUpdates(id, hold: false),
        ]);
      });
    },
  );

  test('hangup discards held watches without starting inference', () async {
    await call.open();
    audio.add(const SpeechOnset(1, 1, 1));
    await call.close();
    verify(() => agents.holdVoiceUpdates(id, hold: true)).called(1);
    verifyNever(() => agents.holdVoiceUpdates(id, hold: false));
  });

  test(
    'falling back to text releases held watches and ignores a late interrupt',
    () async {
      final pending = Completer<InterruptResult>();
      when(() => speech.interrupt(1)).thenAnswer((_) => pending.future);
      await call.open();
      reply('First');
      audio
        ..add(const SpeechOnset(1, 1, 1))
        ..add(const SpeechConfirmed(1, 1, 1))
        ..add(const SpeechUnavailable(1, 'device'));
      verify(() => agents.holdVoiceUpdates(id, hold: false)).called(1);
      await call.retryAudio();
      pending.complete(const InterruptFailed('old device'));
      await Future<void>.delayed(Duration.zero);
      expect(call.state.phase, VoicePhase.listening);
    },
  );

  test(
    'barge-in skips the overlapping draft without stopping a different turn',
    () async {
      await call.open();
      reply('First');
      startReply();
      emit(const TurnText('Meanwhile'));
      audio
        ..add(const SpeechOnset(1, 1, 1))
        ..add(const SpeechConfirmed(1, 1, 1));
      emit(const TurnText(' a job finished.'));
      emit(const TurnFinished());
      audio.add(const SpeechFinal(1, 1, 1, 'Next'));
      verifyNever(() => agents.cancelTurn(id));
      verifyNever(() => speech.speak(2, any(), output: any(named: 'output')));
      reply('Fresh');
      verify(
        () => speech.speak(2, 'Fresh', output: any(named: 'output')),
      ).called(1);
    },
  );

  test('a superseded mute failure cannot silence a newer request', () async {
    await call.open();
    final pending = Completer<MuteResult>();
    when(() => speech.setMuted(muted: true)).thenAnswer((_) => pending.future);
    final first = call.toggleMicrophone();
    await call.toggleMicrophone();
    pending.complete(const MuteFailed('stale'));
    await first;
    expect(call.state.phase, VoicePhase.listening);
  });

  test(
    'device contention leaves VOICE available by text and retryable',
    () async {
      when(repository.acquire).thenReturn(const SpeechRefused('in use'));
      expect(await call.open(), isA<VoiceOpened>());
      expect(call.state.phase, VoicePhase.textOnly);
      expect(call.state.message, 'in use');
      verifyNever(speech.close);
      when(repository.acquire).thenReturn(SpeechAcquired(speech));
      await call.retryAudio();
      expect(call.state.phase, VoicePhase.listening);
      verify(launch).called(1);
    },
  );

  test('draining speech keeps watch updates behind the spoken turn', () {
    fakeAsync((clock) {
      unawaited(call.open());
      clock.flushMicrotasks();
      audio.add(const SpeechOnset(1, 1, 1));
      clock.elapse(const Duration(seconds: 1));
      audio.add(const SpeechDelayed(1, 1, 1));
      clock.elapse(const Duration(seconds: 7));
      audio.add(const SpeechProgress(1, 1, 1));
      clock.elapse(const Duration(seconds: 4));
      verifyNever(() => agents.holdVoiceUpdates(id, hold: false));
      audio
        ..add(const SpeechConfirmed(1, 1, 1))
        ..add(const SpeechFinal(1, 1, 1, 'Please say hello'));
      verifyInOrder([
        () => agents.holdVoiceUpdates(id, hold: true),
        () => agents.submitTo(
          id,
          'Please say hello',
          origin: MessageOrigin.spoken,
        ),
        () => agents.holdVoiceUpdates(id, hold: false),
      ]);
      clock.elapse(const Duration(seconds: 8));
      verifyNever(() => agents.holdVoiceUpdates(id, hold: false));
    });
  });

  test(
    'a stalled utterance releases watches and queues only the final answer',
    () {
      fakeAsync((clock) {
        unawaited(call.open());
        clock.flushMicrotasks();
        audio.add(const SpeechOnset(1, 1, 1));
        for (var i = 0; i < 10; i++) {
          audio.add(const MicLevel(1, 1, 0));
        }
        audio.add(const SpeechDelayed(1, 1, 1));
        expect(call.state.message, 'Transcribing…');
        audio
          ..add(const SpeechConfirmed(1, 1, 1))
          ..add(const SpeechPartial(1, 1, 1, 'Wait'));
        startReply();
        emit(const TurnText('Checking'));
        emit(
          const TurnCall(
            ToolCallDefault(id: '1', name: 'agent_read', arguments: {}),
          ),
        );
        emit(const TurnText('Finished'));
        emit(const TurnFinished());
        clock.elapse(const Duration(seconds: 7));
        verifyNever(
          () => speech.speak(any(), any(), output: any(named: 'output')),
        );
        clock.elapse(const Duration(seconds: 1));
        verify(() => agents.holdVoiceUpdates(id, hold: false)).called(1);
        expect(call.state.message, isNull);
        audio.add(const MicLevel(1, 1, 0));
        expect(call.state.message, isNull);
        verify(
          () => speech.speak(1, 'Finished', output: any(named: 'output')),
        ).called(1);
      });
    },
  );

  test(
    'retry explains missing models, inspection failure and a departed agent',
    () async {
      await call.retryAudio();
      verifyNever(downloads.hasSpeechPackFiles);
      await call.open(VoiceMode.text);
      packs.add(const SpeechPackState(status: SpeechPackStatus.absent));
      await call.retryAudio();
      expect(call.state.message, contains('Download voice models'));
      expect(call.state.phase, VoicePhase.textOnly);
      packs.add(pack);
      when(() => agents.voiceReady(id)).thenAnswer((_) async => false);
      await call.retryAudio();
      expect(call.state.message, contains('disconnected'));
      expect(call.state.phase, VoicePhase.textOnly);
      when(downloads.hasSpeechPackFiles).thenThrow(StateError('storage'));
      await call.retryAudio();
      expect(call.state.message, contains('storage'));
      expect(call.state.phase, VoicePhase.textOnly);
      verifyNever(repository.acquire);
    },
  );

  test(
    'a failed startup stays in text and refuses to overlap a failed shutdown',
    () async {
      when(() => speech.open(any())).thenThrow(StateError('speaker'));
      when(speech.close).thenThrow(StateError('cleanup'));
      await call.open();
      expect(call.state.message, contains('speaker'));
      await call.retryAudio();
      expect(call.state.message, contains('cleanup'));
      verify(repository.acquire).called(1);
      final notice = VoiceCommands(call, providers, selection).notices.first;
      await call.close();
      expect(await notice, contains('cleanup'));
    },
  );

  test(
    'a microphone control failure keeps the agent available by text',
    () async {
      await call.open();
      when(
        () => speech.setMuted(muted: true),
      ).thenAnswer((_) async => const MuteFailed('device'));
      await call.toggleMicrophone();
      expect(call.state.phase, VoicePhase.textOnly);
      expect(call.state.message, 'device');
      verifyNever(() => agents.closeVoice(releasing: any(named: 'releasing')));
    },
  );

  test(
    'barge-in during prefill rejects old output that arrives after a final',
    () async {
      await call.open();
      startReply();
      audio.add(const SpeechOnset(1, 1, 1));
      verifyNever(() => agents.cancelTurn(id));
      audio.add(const SpeechConfirmed(1, 1, 1));
      verify(() => agents.cancelTurn(id)).called(1);
      audio.add(const SpeechFinal(1, 1, 1, 'next'));
      emit(const TurnText('late'));
      emit(const TurnFinished());
      verifyNever(
        () => speech.speak(any(), any(), output: any(named: 'output')),
      );
      reply('new answer');
      verify(
        () => speech.speak(1, 'new answer', output: any(named: 'output')),
      ).called(1);
    },
  );

  test(
    'talk mode waits for device acknowledgement before draining replies',
    () async {
      when(
        () => speech.open(any()),
      ).thenAnswer((_) async => const SpeechOpened(handsFree: false));
      final pending = Completer<MuteResult>();
      when(
        () => speech.setMuted(muted: true),
      ).thenAnswer((_) => pending.future);
      await call.open();
      await call.toggleMicrophone();
      reply('news');
      audio.add(const SpeechFinal(1, 1, 1, 'next'));
      verifyNever(
        () => speech.speak(any(), any(), output: any(named: 'output')),
      );
      pending.complete(const MuteApplied());
      await pumpEventQueue();
      verify(
        () => speech.speak(1, 'news', output: any(named: 'output')),
      ).called(1);
    },
  );

  test(
    'the model lease outlives the device and ends before the call slot',
    () async {
      final device = Completer<SpeechCloseResult>();
      final unlocked = Completer<void>();
      when(speech.close).thenAnswer((_) => device.future);
      when(downloads.acquireSpeechPack).thenAnswer(
        (_) async => SpeechPackInUse(
          asr: 'asr',
          tts: 'tts',
          voices: 'voices',
          release: () async {
            expect(slot.acquire(), isNull);
            unlocked.complete();
          },
        ),
      );
      await call.open();
      final closing = call.close();
      await pumpEventQueue();
      expect(unlocked.isCompleted, isFalse);
      device.complete(const SpeechClosed());
      await closing;
      expect(unlocked.isCompleted, isTrue);
      expect(slot.acquire(), isNotNull);
    },
  );

  test(
    'closing while awaiting a pack lease releases it without opening a device',
    () async {
      final pending = Completer<SpeechPackAccess>();
      final unlocked = Completer<void>();
      when(
        downloads.acquireSpeechPack,
      ).thenAnswer((_) => pending.future);
      final opening = call.open();
      await pumpEventQueue();
      final closing = call.close();
      pending.complete(
        SpeechPackInUse(
          asr: 'asr',
          tts: 'tts',
          voices: 'voices',
          release: () async => unlocked.complete(),
        ),
      );
      await closing;
      expect(await opening, isA<VoiceRejected>());
      expect(unlocked.isCompleted, isTrue);
      verifyNever(repository.acquire);
    },
  );

  test('removal after inspection leaves a retryable text session', () async {
    when(
      downloads.acquireSpeechPack,
    ).thenAnswer((_) async => const SpeechPackRefused('changed'));
    expect(await call.open(), isA<VoiceOpened>());
    expect(call.state.phase, VoicePhase.textOnly);
    expect(call.state.message, 'changed');
    verifyNever(repository.acquire);
    when(
      downloads.acquireSpeechPack,
    ).thenAnswer(
      (_) async => SpeechPackInUse(
        asr: 'asr',
        tts: 'tts',
        voices: 'voices',
        release: () async {},
      ),
    );
    await call.retryAudio();
    expect(call.state.phase, VoicePhase.listening);
  });
}
