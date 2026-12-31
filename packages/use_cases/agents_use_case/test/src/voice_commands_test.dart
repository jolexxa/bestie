import 'dart:async';

import 'package:agent_repository/agent_repository.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart'
    show AgentRuntime;
import 'package:agents_use_case/agents_use_case.dart';
import 'package:asset_download_repository/asset_download_repository.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:config_repository/config_repository.dart';
import 'package:config_repository/testing.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:provider_protocol/provider_protocol.dart';
import 'package:provider_repository/provider_repository.dart';
import 'package:rxdart/rxdart.dart';
import 'package:speech_repository/speech_repository.dart';
import 'package:test/test.dart';

import '../helpers/sound_effects.dart';

class _Agents extends Mock implements AgentRepository {}

class _Providers extends Mock implements ProviderRepository {}

class _Runtime extends Mock implements AgentRuntime {}

class _Speech extends Mock implements SpeechSession {}

class _SpeechRepository extends Mock implements SpeechRepository {}

class _Session extends Mock implements AgentSession {}

class _Downloads extends Mock implements AssetDownloadRepository {}

const _ready = SpeechPackState(
  status: SpeechPackStatus.ready,
);
const _empty = SpeechPackState(status: SpeechPackStatus.absent);

ProviderStatus _model(String provider, String name) => ProviderStatusReady(
  model: ResolvedModel(
    ref: ProviderModelRef(providerId: provider, modelId: 'model'),
    name: name,
    providerName: provider,
    contextWindow: 4096,
    supportsTools: true,
  ),
  runtime: _Runtime(),
  maxAgents: 3,
  deviceBytes: null,
);

extension on PaneContent {
  List<String> get notes => [
    for (final section in sections)
      for (final note in section.notes) note.spans.map((s) => s.text).join(),
  ];
  List<String> get labels => rows.map((row) => row.label).toList();
  Future<PaneActionResult> choose(String label) =>
      rows.singleWhere((row) => row.label == label).actions.single.invoke();
}

void main() {
  final keys = ChatConfigKeys.defaults(defaultSystemPrompt: '');
  late FakeConfigRepository config;
  late VoiceSelection selection;
  late _Downloads downloads;
  late _Speech speech;
  late BehaviorSubject<SpeechPackState> packs;
  late BehaviorSubject<ProviderStatus> providers;
  late VoiceCallCoordinator call;
  late VoiceCommands adapter;
  late Pane setup;
  late List<Command> commands;
  late VoiceCallSlot slot;
  Command command(String name) =>
      commands.singleWhere((item) => item.id == 'voice.$name');
  Future<CommandResult> run(String name) =>
      (command(name).body as CommandFlow).invoke(const Answers.empty());
  Future<PaneContent> content() => setup.content('').first;
  Future<VoiceCallState> waitForPhase(VoicePhase phase) =>
      call.changes.firstWhere((state) => state.phase == phase);

  setUpAll(() {
    registerSoundFallbacks();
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
    final agents = _Agents();
    final session = _Session();
    final provider = _Providers();
    speech = _Speech();
    final repository = _SpeechRepository();
    when(repository.acquire).thenReturn(SpeechAcquired(speech));
    downloads = _Downloads();
    providers = BehaviorSubject.seeded(_model('local', 'Chat'));
    packs = BehaviorSubject.seeded(_empty);
    when(() => provider.statusStream).thenAnswer((_) => providers.stream);
    when(() => provider.status).thenAnswer((_) => providers.value);
    when(() => downloads.speechPacks).thenAnswer((_) => packs.stream);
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
    when(downloads.hasSpeechPackFiles).thenAnswer(
      (_) async => packs.value.status == SpeechPackStatus.ready,
    );
    when(downloads.refreshSpeechPack).thenAnswer((_) async => packs.value);
    when(
      () => agents.openVoice(
        systemPrompt: 'prompt',
        tools: voiceAgentToolDefinitions,
        reasoningMode: 'auto',
      ),
    ).thenAnswer((_) async => const SubagentStarted('voice'));
    when(
      () => agents.closeVoice(releasing: any(named: 'releasing')),
    ).thenAnswer((_) async {});
    when(() => agents.sessionFor('voice')).thenReturn(session);
    when(() => session.turnSequence).thenReturn(0);
    when(() => session.conversationPhase).thenReturn(ConversationPhase.idle);
    when(() => session.sequencedEvents).thenAnswer((_) => const Stream.empty());
    when(() => speech.events).thenAnswer((_) => const Stream.empty());
    when(speech.close).thenAnswer((_) async => const SpeechClosed());
    slot = VoiceCallSlot();
    call = VoiceSupport.interactive(
      speech: repository,
      effects: mutedEffects(),
      downloads: downloads,
      slot: slot,
      prompt: 'prompt',
      tools: voiceAgentToolDefinitions,
    ).attach(agents, provider, selection)!;
    adapter = VoiceCommands(call, provider, selection);
    commands = adapter.commands;
    setup = (command('models').body as CommandPane).pane;
  });

  tearDown(() async {
    await call.dispose();
    await config.dispose();
    await packs.close();
    await providers.close();
  });

  test(
    'Choose voice lists all English voices and follows the saved choice',
    () async {
      final choose = command('choose');
      expect(choose.title, 'Choose voice');
      final pane = (choose.body as CommandPane).pane;
      expect(pane.title, choose.title);
      expect(pane.filter, PaneFilter.fuzzy);
      expect(pane.placeholder, contains('name or region'));
      final live = StreamIterator(pane.content(''));
      addTearDown(live.cancel);
      expect(await live.moveNext(), isTrue);
      final rows = live.current.rows;
      expect(rows, hasLength(42));
      expect(rows.map((row) => row.id).toSet(), hasLength(42));
      expect(rows.first.label, 'Tilly');
      expect(rows.first.glyph, '●');
      expect(rows.first.trailing.single.text, 'UK');
      expect(rows.first.keywords, contains('British'));
      final us = rows.singleWhere((row) => row.label == 'Zoey');
      expect(us.trailing.single.text, 'US');
      expect(us.keywords, contains('American'));
      final grub = rows.singleWhere((row) => row.label == 'Grub the Ogre');
      expect(grub.trailing.single.text, 'Character');
      expect(grub.keywords, contains('Grub the Ogre'));
      expect(grub.glyph, '○');
      expect((await choose.status.first)!.spans.single.text, 'Tilly · UK');
      expect(await live.current.choose('Grub the Ogre'), isA<PaneClose>());
      expect(config.resolve(keys.voice.global), SpeechVoice.grubTheOgre);
      expect(await live.moveNext(), isTrue);
      expect(live.current.rows.first.label, 'Grub the Ogre');
      expect(live.current.rows.where((row) => row.glyph == '●'), hasLength(1));
      expect(
        (await choose.status.first)!.spans.single.text,
        'Grub the Ogre · Character',
      );
      verifyNever(downloads.refreshSpeechPack);
      verifyNever(() => speech.open(any()));
    },
  );

  test('Speaking speed selects a preset without starting a call', () async {
    final speed = command('speed');
    final pane = (speed.body as CommandPane).pane;
    expect(speed.title, 'Speaking speed');
    expect(pane.title, speed.title);
    expect(pane.placeholder, contains('speed'));
    expect((await speed.status.first)!.spans.single.text, '1×');
    final live = StreamIterator(pane.content(''));
    addTearDown(live.cancel);
    expect(await live.moveNext(), isTrue);
    expect(live.current.notes.single, contains('next spoken reply'));
    expect(live.current.labels, [
      '1×',
      '0.75×',
      '1.25×',
      '1.5×',
      '1.75×',
      '2×',
    ]);
    final rows = live.current.rows;
    expect(rows.first.glyph, '●');
    expect(rows.first.trailing.single.text, 'Normal');
    expect(rows.last.glyph, '○');
    expect(rows.last.keywords, contains('2x'));
    expect(await live.current.choose('2×'), isA<PaneClose>());
    expect(config.resolve(keys.speechSpeed.global), 2);
    expect(selection.current, SpeechVoice.tilly);
    expect(await live.moveNext(), isTrue);
    expect(live.current.rows.first.label, '2×');
    expect(live.current.rows.where((row) => row.glyph == '●'), hasLength(1));
    expect(live.current.rows.map((row) => row.id).toSet(), hasLength(6));
    expect((await speed.status.first)!.spans.single.text, '2×');
    verifyNever(downloads.refreshSpeechPack);
    verifyNever(() => speech.open(any()));
  });

  test(
    'a speed selected in config moves to the top with no duplicates',
    () async {
      final speed = command('speed');
      final pane = (speed.body as CommandPane).pane;
      final current = StreamIterator(pane.content(''));
      addTearDown(current.cancel);
      expect(await current.moveNext(), isTrue);
      config.commit({keys.speechSpeed.global: const ConfigEdit.set(1.25)});
      expect(await current.moveNext(), isTrue);
      expect(current.current.labels, [
        '1.25×',
        '0.75×',
        '1×',
        '1.5×',
        '1.75×',
        '2×',
      ]);
      expect(current.current.rows.first.glyph, '●');
      expect((await speed.status.first)!.spans.single.text, '1.25×');
      expect(await current.current.choose('1×'), isA<PaneClose>());
      expect(selection.speed, 1);
      expect(await current.moveNext(), isTrue);
      expect(current.current.rows, hasLength(6));
    },
  );

  test('a rejected speed change keeps the previous speed', () async {
    config.commitFailure = ConfigCommitFailed.readOnly;
    final pane = (command('speed').body as CommandPane).pane;
    final list = await pane.content('').first;
    final result = await list.choose('0.75×') as PaneRejected;
    expect(result.reason, ConfigCommitFailed.readOnly.message);
    expect(selection.speed, 1);
  });

  test('the saved palette choice loads when a call first connects', () async {
    final pane = (command('choose').body as CommandPane).pane;
    final choices = await pane.content('').first;
    expect(await choices.choose('Grub the Ogre'), isA<PaneClose>());
    packs.add(_ready);
    when(
      () => speech.open(any()),
    ).thenAnswer((_) async => const SpeechOpened());
    await call.open();
    final models =
        verify(() => speech.open(captureAny())).captured.single as SpeechModels;
    expect(models.voice, p.join('voices', 'cYtsRSxV5q9IMehn.safetensors'));
  });

  test('a rejected save leaves the previous voice selected', () async {
    config.commitFailure = ConfigCommitFailed.readOnly;
    final pane = (command('choose').body as CommandPane).pane;
    final list = await pane.content('').first;
    final result = await list.choose('Zoey') as PaneRejected;
    expect(result.reason, ConfigCommitFailed.readOnly.message);
    expect(selection.current, SpeechVoice.tilly);
  });

  test('Call VOICE shows live pack progress without opening setup', () async {
    final call = command('call');
    expect(call.tier, CommandTier.primary);
    final live = StreamIterator(call.status);
    addTearDown(live.cancel);
    expect(await live.moveNext(), isTrue);
    expect(live.current, isNull);

    packs.add(const SpeechPackState(status: SpeechPackStatus.active));
    expect(await live.moveNext(), isTrue);
    expect(live.current!.spans.single.text, contains('Downloading'));
    expect(live.current!.progress, isNull);

    packs.add(
      const SpeechPackState(
        status: SpeechPackStatus.active,
        transferredBytes: 700,
        verifiedBytes: 400,
        totalBytes: 1000,
      ),
    );
    expect(await live.moveNext(), isTrue);
    expect(live.current!.spans.single.text, contains('70%'));
    expect(live.current!.progress, .7);
    await live.cancel();

    packs.add(
      const SpeechPackState(
        status: SpeechPackStatus.active,
        transferredBytes: 1000,
        totalBytes: 1000,
      ),
    );
    final verifying = await call.status.first;
    expect(verifying!.spans.single.text, contains('Verifying'));
    expect(verifying.progress, 1);
    packs.add(_ready);
    expect(await call.status.first, isNull);
    verifyNever(downloads.refreshSpeechPack);
    verifyNever(downloads.downloadSpeechPack);
    verifyNever(() => speech.open(any()));
  });

  test('the palette distinguishes saved, busy and failed downloads', () async {
    final statuses = command('call').status;
    packs.add(
      const SpeechPackState(
        status: SpeechPackStatus.paused,
        transferredBytes: 10,
        totalBytes: 40,
      ),
    );
    final paused = await statuses.first;
    expect(paused!.spans.single.text, contains('paused'));
    expect(paused.progress, .25);
    packs.add(const SpeechPackState(status: SpeechPackStatus.busy));
    final busy = await statuses.first;
    expect(busy!.spans.single.text, contains('another window'));
    expect(busy.progress, isNull);
    packs.add(const SpeechPackState(status: SpeechPackStatus.failed));
    final failed = await statuses.first;
    expect(failed!.spans.single.tone, PaneTone.warning);
    expect(failed.progress, isNull);
    verifyNever(downloads.downloadSpeechPack);
  });

  test(
    'the open pane identifies hosted text recipients and follows model changes',
    () async {
      packs.add(
        const SpeechPackState(
          status: SpeechPackStatus.absent,
          totalBytes: 775425625,
        ),
      );
      expect(setup.title, contains('voice'));
      expect(setup.filter, PaneFilter.none);
      final live = StreamIterator(setup.content(''));
      addTearDown(live.cancel);
      expect(await live.moveNext(), isTrue);
      expect(live.current.notes, contains('Local model · Chat'));
      expect(
        live.current.notes,
        contains('Up to 775 MB to download • 775 MB on disk'),
      );
      final name = 'long-model-' * 8;
      providers.add(_model('remote', name));
      expect(await live.moveNext(), isTrue);
      expect(live.current.notes, contains(startsWith('Hosted model')));
      expect(
        live.current.notes,
        everyElement(hasLength(lessThanOrEqualTo(52))),
      );
      expect(live.current.notes.join(), contains(name));
      providers.add(const ProviderStatusUnconfigured());
      expect(await live.moveNext(), isTrue);
      expect(live.current.notes, contains('No chat model selected'));
      expect(
        await live.current.choose('Chat with VOICE by text'),
        isA<PaneRejected>(),
      );
      verifyNever(downloads.downloadSpeechPack);
    },
  );

  test('the installed pack shows its size and voice count', () async {
    packs.add(
      const SpeechPackState(
        status: SpeechPackStatus.ready,
        totalBytes: 775425625,
      ),
    );
    expect((await content()).notes, contains('775 MB installed • 42 voices'));
  });

  test('source URLs and long license lines are readable across rows', () async {
    final url = 'https://example.com/${"x" * 120}';
    packs.add(
      SpeechPackState(
        status: SpeechPackStatus.absent,
        notices: 'Terms\n\n$url',
      ),
    );
    final result =
        await (await content()).choose('Sources and terms') as PanePush;
    expect(result.pane.title, contains('terms'));
    final rows = (await result.pane.content('').first).labels;
    expect(rows.take(2), ['Terms', '']);
    expect(rows.skip(2).join(), url);
    expect(rows, everyElement(hasLength(lessThanOrEqualTo(52))));
  });

  test('a failed transfer reports its reason outside the setup pane', () async {
    packs.add(const SpeechPackState(status: SpeechPackStatus.active));
    final notice = adapter.notices.first;
    await Future<void>.delayed(Duration.zero);
    packs.add(
      const SpeechPackState(
        status: SpeechPackStatus.failed,
        reason: 'Network unreachable',
      ),
    );
    expect(await notice, 'Network unreachable');
  });

  test(
    'downloads need consent and show verified progress separately',
    () async {
      when(downloads.downloadSpeechPack).thenAnswer((_) async => packs.value);
      when(downloads.pauseSpeechPack).thenAnswer((_) async => packs.value);
      expect(await run('call'), isA<CommandShowPane>());
      verifyNever(downloads.downloadSpeechPack);
      expect(
        await (await content()).choose('Download and install'),
        isA<PaneStay>(),
      );
      verify(downloads.downloadSpeechPack).called(1);
      packs.add(
        const SpeechPackState(
          status: SpeechPackStatus.active,
          totalBytes: 10000000,
          transferredBytes: 7000000,
          verifiedBytes: 4000000,
        ),
      );
      final downloading = await content();
      final row = downloading.rows.first;
      expect(row.label, contains('7 MB transferred'));
      expect(row.progress!.label, '4 MB verified');
      expect((row.progress! as PaneFraction).value, .7);
      final notice = adapter.notices.first;
      await Future<void>.delayed(Duration.zero);
      expect(await downloading.choose('Pause'), isA<PaneStay>());
      verify(downloads.pauseSpeechPack).called(1);
      packs.add(const SpeechPackState(status: SpeechPackStatus.paused));
      expect(await notice, contains('paused'));
      expect(
        (await content()).labels,
        containsAll(['Resume download', 'Remove partial files']),
      );
      packs.add(
        const SpeechPackState(
          status: SpeechPackStatus.failed,
          reason: 'Out of space',
        ),
      );
      final failed = await content();
      expect(failed.labels, contains('Retry download'));
      expect(failed.notes, contains('Out of space'));
      packs.add(const SpeechPackState(status: SpeechPackStatus.busy));
      final busy = await content();
      expect(busy.labels, isNot(contains('Remove partial files')));
      expect(await busy.choose('Refresh'), isA<PaneStay>());
      verifyNever(downloads.downloadSpeechPack);
    },
  );

  test(
    'removal only dismisses confirmation after the pack is absent',
    () async {
      packs.add(_ready);
      final remove =
          await (await content()).choose('Remove voice models') as PanePush;
      expect(remove.pane.title, contains('Remove'));
      final pane = await remove.pane.content('').first;
      expect(await pane.choose('Keep files'), isA<PanePop>());
      verifyNever(downloads.removeSpeechPack);
      when(downloads.removeSpeechPack).thenAnswer(
        (_) async => const SpeechPackState(
          status: SpeechPackStatus.failed,
          reason: 'Read-only storage',
        ),
      );
      final failure = await pane.choose('Remove files') as PaneRejected;
      expect(failure.reason, 'Read-only storage');
      when(downloads.removeSpeechPack).thenAnswer((_) async => _empty);
      expect(await pane.choose('Remove files'), isA<PanePop>());
    },
  );

  test('calling from setup closes the pane before acquiring models', () async {
    packs.add(_ready);
    final lease = Completer<SpeechPackAccess>();
    when(
      downloads.acquireSpeechPack,
    ).thenAnswer((_) => lease.future);
    expect(await (await content()).choose('Call VOICE'), isA<PaneClose>());
    expect(call.state.phase, VoicePhase.connecting);
    verifyNever(() => speech.open(any()));
    lease.complete(const SpeechPackRefused('Voice files are busy.'));
    final fallback = await waitForPhase(VoicePhase.textOnly);
    expect(fallback.message, 'Voice files are busy.');
  });

  test(
    'download completion offers audio retry without opening the mic',
    () async {
      packs.add(const SpeechPackState(status: SpeechPackStatus.active));
      expect(
        await (await content()).choose('Chat with VOICE by text'),
        isA<PaneClose>(),
      );
      await waitForPhase(VoicePhase.textOnly);
      final notice = adapter.notices.first;
      await Future<void>.delayed(Duration.zero);
      packs.add(_ready);
      expect(await notice, contains('Retry voice audio'));
      final ready = await content();
      expect(ready.labels, contains('Retry voice audio'));
      expect(ready.labels, isNot(contains('Call VOICE')));
      expect(ready.labels, isNot(contains('Remove voice models')));
      verifyNever(() => speech.open(any()));
      final denied = Completer<SpeechOpenResult>();
      when(() => speech.open(any())).thenAnswer((_) => denied.future);
      expect(await ready.choose('Retry voice audio'), isA<PaneClose>());
      expect(call.state.phase, VoicePhase.connecting);
      expect(await ready.choose('Retry voice audio'), isA<PaneRejected>());
      denied.complete(const SpeechOpenFailed('Microphone denied'));
      final failure = await waitForPhase(VoicePhase.textOnly);
      expect(failure.message, contains('Microphone denied'));
      final granted = Completer<SpeechOpenResult>();
      when(() => speech.open(any())).thenAnswer((_) => granted.future);
      expect(await run('retry'), isA<CommandRan>());
      expect(call.state.phase, VoicePhase.connecting);
      granted.complete(const SpeechOpened());
      await waitForPhase(VoicePhase.listening);
      verify(() => speech.open(any())).called(2);
    },
  );

  test('the microphone command names the action before each tap', () async {
    packs.add(_ready);
    final mute = command('mute');
    expect(mute.tier, CommandTier.contextual);
    expect(mute.shortcut, 'F8');
    expect(mute.keywords, contains('talk'));
    expect(await mute.status.first, isNull);
    when(
      () => speech.open(any()),
    ).thenAnswer((_) async => const SpeechOpened());
    when(
      () => speech.setMuted(muted: true),
    ).thenAnswer((_) async => const MuteApplied());
    await run('call');
    await waitForPhase(VoicePhase.listening);
    expect((await mute.status.first)!.spans.single.text, 'Mute');
    await run('mute');
    expect((await mute.status.first)!.spans.single.text, 'Unmute');
    await call.close();
    when(
      () => speech.open(any()),
    ).thenAnswer((_) async => const SpeechOpened(handsFree: false));
    await run('call');
    await waitForPhase(VoicePhase.muted);
    expect((await mute.status.first)!.spans.single.text, 'Talk once');
  });

  test('microphone levels do not refresh palette commands', () async {
    packs.add(_ready);
    final audio = StreamController<SpeechEvent>.broadcast(sync: true);
    addTearDown(audio.close);
    when(() => speech.events).thenAnswer((_) => audio.stream);
    when(
      () => speech.open(any()),
    ).thenAnswer((_) async => const SpeechOpened());
    expect(await run('call'), isA<CommandRan>());
    await waitForPhase(VoicePhase.listening);
    final updates = <VoiceCallState>[];
    final subscription = adapter.changes.listen(updates.add);
    addTearDown(subscription.cancel);
    audio.add(const MicLevel(1, 1, 0.5));
    await Future<void>.delayed(Duration.zero);
    expect(call.state.level, 0.5);
    expect(updates, hasLength(1));
  });

  test(
    'controls recheck call state and stale setup actions cannot start audio',
    () async {
      packs.add(_ready);
      final action = await content();
      final lease = slot.acquire()!;
      expect(await run('call'), isA<CommandRejected>());
      lease.release();
      packs.add(_empty);
      expect(await action.choose('Call VOICE'), isA<PaneStay>());
      verifyNever(() => speech.open(any()));
      packs.add(_ready);
      when(
        () => speech.open(any()),
      ).thenAnswer((_) async => const SpeechOpened());
      when(
        () => speech.setMuted(muted: true),
      ).thenAnswer((_) async => const MuteApplied());
      expect(await command('call').availability.first, isA<Available>());
      expect(await command('mute').availability.first, isA<Unavailable>());
      final enabled = command('mute').availability.firstWhere(
        (value) => value is Available,
      );
      expect(await run('call'), isA<CommandRan>());
      expect(await enabled, isA<Available>());
      expect(await command('mute').availability.first, isA<Available>());
      expect(await command('stop').availability.first, isA<Unavailable>());
      expect(await command('show').availability.first, isA<Available>());
      expect(await command('end').availability.first, isA<Available>());
      expect(await command('retry').availability.first, isA<Unavailable>());
      expect(await run('show'), isA<CommandRan>());
      expect(await run('mute'), isA<CommandRan>());
      expect(call.state.muted, isTrue);
      expect(await run('end'), isA<CommandRan>());
      expect(await run('mute'), isA<CommandRejected>());
    },
  );
}
