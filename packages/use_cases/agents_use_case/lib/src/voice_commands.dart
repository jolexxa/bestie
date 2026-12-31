part of 'agents_use_case.dart';

extension _VoiceCommands on VoiceCallCoordinator {
  List<Command> get commands => [
    Command(
      id: 'voice.call',
      title: 'Call VOICE',
      group: 'Voice',
      glyph: '◉',
      description: 'Talk to VOICE using your default microphone and speakers',
      availability: gatedAvailability(
        () => state,
        changes,
        (call) => call.active
            ? const Unavailable('Already connected')
            : const Available(),
      ),
      body: CommandFlow(
        running: 'Checking voice models…',
        invoke: (_) => open(),
      ),
    ),
    Command(
      id: 'voice.models',
      title: 'Download voice models',
      group: 'Voice',
      description: 'Set up, pause, resume or remove local speech models',
      availability: alwaysAvailable(),
      body: CommandPane(_VoiceSetup(this)),
    ),
    _control('show', 'Show VOICE', (call) => call.id != null, () async {
      if (state.id case final id?) _view(id);
    }),
    _control(
      'mute',
      'Mute or unmute microphone',
      (call) => call.canMute,
      toggleMicrophone,
      shortcut: 'F8',
    ),
    _control('stop', 'Stop spoken reply', (call) => call.speaking, interrupt),
    _control(
      'retry',
      'Retry voice audio',
      (call) => call.phase == VoicePhase.textOnly,
      retryAudio,
    ),
    _control(
      'end',
      'Hang up VOICE',
      (call) => call.active,
      close,
      shortcut: 'F9',
    ),
  ];

  Command _control(
    String name,
    String title,
    bool Function(VoiceCallState) canRun,
    Future<void> Function() run, {
    String? shortcut,
  }) => Command(
    id: 'voice.$name',
    title: title,
    description: title,
    group: 'Voice',
    shortcut: shortcut,
    availability: gatedAvailability(
      () => state,
      changes,
      (call) => canRun(call)
          ? const Available()
          : const Unavailable('No active audio'),
    ),
    body: CommandFlow(
      invoke: (_) async {
        if (!canRun(state)) {
          return const CommandRejected('Voice state changed.');
        }
        await run();
        return const CommandRan();
      },
    ),
  );

  String get _modelLabel {
    final ready = _providers.status;
    if (ready is! ProviderStatusReady) return 'No chat model selected';
    final model = ready.model;
    final location = model.ref.providerId == 'local' ? 'local' : 'hosted';
    return '${model.name} ($location)';
  }
}

String _label(SpeechPackStatus status) => switch (status) {
  SpeechPackStatus.failed => 'Retry download',
  SpeechPackStatus.paused => 'Resume download',
  _ => 'Download and install',
};

@PartOf(AgentsUseCase)
final class _VoiceSetup extends Pane {
  const _VoiceSetup(this.call);
  final VoiceCallCoordinator call;

  @override
  String get title => 'Set up voice calls';
  @override
  PaneFilter get filter => PaneFilter.none;

  @override
  Stream<PaneContent> content(String query) async* {
    final downloads = call.downloads;
    await downloads.refreshSpeechPack();
    yield* Rx.combineLatest2(downloads.speechPacks, call.changes, _content);
  }

  PaneContent _content(SpeechPackState pack, VoiceCallState state) {
    final downloads = call.downloads;
    final status = pack.status;
    final active = status == SpeechPackStatus.active;
    final busy = status == SpeechPackStatus.busy;
    final ready = status == SpeechPackStatus.ready;
    final progress = pack.totalBytes == 0
        ? 0.0
        : (pack.transferredBytes / pack.totalBytes).clamp(0.0, 1.0);
    PaneRow row(String label, Future<PaneActionResult> Function() action) =>
        PaneRow(
          id: label,
          label: label,
          actions: [PaneAction.primary(label: label, invoke: action)],
        );
    return PaneContent([
      PaneSection(
        notes: [
          const PaneNote([
            PaneSpan('Recognition and synthesis run locally on your CPU.'),
          ]),
          const PaneNote([PaneSpan('Microphone audio stays on this device.')]),
          PaneNote([
            PaneSpan('Text and requested excerpts go to ${call._modelLabel}.'),
          ]),
          const PaneNote([PaneSpan('1.38 GB to download • 1.37 GB installed')]),
          if (busy)
            const PaneNote([
              PaneSpan('Another Bestie window is downloading voice models.'),
            ]),
          if (pack.reason case final reason?)
            PaneNote([PaneSpan(reason, PaneTone.warning)]),
        ],
        rows: [
          if (ready && !state.active)
            row('Call VOICE', () async {
              final result = await call.open();
              if (result is CommandRejected) return PaneRejected(result.reason);
              return const PaneClose();
            }),
          if (active || busy || status == SpeechPackStatus.paused)
            PaneRow(
              id: 'progress',
              label: 'Voice models',
              progress: PaneFraction(
                progress,
                label: '${(pack.verifiedBytes / 1e6).floor()} MB verified',
              ),
            ),
          if (active)
            row('Pause', () async {
              await downloads.pauseSpeechPack();
              return const PaneStay();
            })
          else if (busy)
            row('Refresh', () async {
              await downloads.refreshSpeechPack();
              return const PaneStay();
            })
          else if (!ready)
            row(_label(status), () async {
              await downloads.downloadSpeechPack();
              return const PaneStay();
            }),
          if (!state.active)
            row('Chat with VOICE by text', () async {
              final result = await call.open(textOnly: true);
              if (result is CommandRejected) return PaneRejected(result.reason);
              return const PaneClose();
            }),
          row(
            'Sources and terms',
            () async => PanePush(_VoiceTerms(pack.notices)),
          ),
          if (!active &&
              !busy &&
              !state.active &&
              status != SpeechPackStatus.absent)
            row(
              ready ? 'Remove voice models' : 'Remove partial files',
              () async => PanePush(_RemoveVoice(call)),
            ),
        ],
      ),
    ]);
  }
}

@PartOf(AgentsUseCase)
final class _RemoveVoice extends Pane {
  const _RemoveVoice(this.call);
  final VoiceCallCoordinator call;
  @override
  String get title => 'Remove voice files?';
  @override
  Stream<PaneContent> content(String query) => Stream.value(
    PaneContent([
      PaneSection(
        rows: [
          PaneRow(
            id: 'cancel',
            label: 'Keep files',
            actions: [
              PaneAction.primary(
                label: 'Back',
                invoke: () async => const PanePop(),
              ),
            ],
          ),
          PaneRow(
            id: 'remove',
            label: 'Remove files',
            actions: [
              PaneAction.primary(
                label: 'Remove',
                danger: true,
                invoke: () async {
                  if (call.state.active) {
                    return const PaneRejected('Hang up first.');
                  }
                  await call.downloads.removeSpeechPack();
                  return const PanePop();
                },
              ),
            ],
          ),
        ],
      ),
    ]),
  );
}

@PartOf(AgentsUseCase)
final class _VoiceTerms extends Pane {
  const _VoiceTerms(this.notices);
  final String notices;
  @override
  String get title => 'Speech sources and terms';
  @override
  Stream<PaneContent> content(String query) async* {
    final lines = const LineSplitter().convert(notices);
    yield PaneContent([
      PaneSection(
        rows: [
          for (var i = 0; i < lines.length; i++)
            PaneRow(id: 'terms-$i', label: lines[i]),
        ],
      ),
    ]);
  }
}
