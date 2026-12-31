part of 'agents_use_case.dart';

@PartOf(AgentsUseCase)
final class VoiceCommands {
  const VoiceCommands(this.call, this._providers, this._selection);
  final VoiceCallCoordinator call;
  final ProviderRepository _providers;
  final VoiceSelection _selection;

  VoiceCallState get state => call.state;
  Stream<VoiceCallState> get changes => call.changes.distinct(
    (previous, next) =>
        previous.phase == next.phase &&
        previous.id == next.id &&
        previous.speaking == next.speaking,
  );
  AssetDownloadRepository get downloads => call.downloads;

  Future<CommandResult> open([VoiceMode mode = VoiceMode.audio]) async =>
      switch (await call.start(mode).admitted) {
        VoiceOpened() => const CommandRan(),
        VoiceSetupRequired() => CommandShowPane(_VoiceSetup(this)),
        VoiceBusy() => const CommandRejected(
          'Another call is active or ending.',
        ),
        VoiceRejected(:final reason) => CommandRejected(reason),
      };

  Stream<String> get notices => Rx.merge([
    _downloadNotices,
    call.changes
        .skip(1)
        .where((state) => !state.active)
        .map((state) => state.message)
        .whereNotNull(),
  ]);

  Stream<String> get _downloadNotices => downloads.speechPacks
      .pairwise()
      .where(
        (pair) =>
            pair.first.status == SpeechPackStatus.active &&
            pair.last.status != SpeechPackStatus.active,
      )
      .map(
        (pair) => switch (pair.last.status) {
          SpeechPackStatus.ready when state.phase == VoicePhase.textOnly =>
            'Voice is ready. Ctrl+P → Retry voice audio',
          SpeechPackStatus.ready => 'Voice is ready. Ctrl+P → Call VOICE',
          SpeechPackStatus.paused => 'Voice download paused.',
          _ => pair.last.reason ?? 'Check Download voice models for details.',
        },
      );

  List<Command> get commands => [
    Command(
      id: 'voice.call',
      title: 'Call VOICE',
      group: 'Voice',
      glyph: '◉',
      tier: CommandTier.primary,
      description: 'Talk to VOICE using your default microphone and speakers',
      status: downloads.speechPacks.map((pack) => pack.commandStatus),
      availability: gatedAvailability(
        () => state,
        changes,
        (state) => state.phase == VoicePhase.ending
            ? const Unavailable('Ending call')
            : const Available(),
      ),
      body: CommandFlow(
        running: 'Checking voice models…',
        invoke: (_) => open(),
      ),
    ),
    Command(
      id: 'voice.choose',
      title: 'Choose voice',
      group: 'Voice',
      glyph: '♪',
      description: 'Choose the voice for the next spoken reply',
      keywords: 'speaker narration accent character',
      availability: alwaysAvailable(),
      status: _selection.changes.map(
        (voice) =>
            CommandStatus([PaneSpan('${voice.label} · ${voice.region}')]),
      ),
      body: CommandPane(_VoicePicker(_selection)),
    ),
    Command(
      id: 'voice.speed',
      title: 'Speaking speed',
      group: 'Voice',
      glyph: '»',
      description: 'Change how fast VOICE speaks starting with the next reply',
      keywords: 'speech playback speed pace rate faster slower',
      availability: alwaysAvailable(),
      status: _selection.speedChanges.map(
        (speed) => CommandStatus([PaneSpan(speed.speedLabel)]),
      ),
      body: CommandPane(_SpeedPicker(_selection)),
    ),
    Command(
      id: 'voice.models',
      title: 'Download voice models',
      group: 'Voice',
      glyph: '↓',
      description: 'Set up, pause, resume or remove local speech models',
      availability: alwaysAvailable(),
      body: CommandPane(_VoiceSetup(this)),
    ),
    _control('show', 'Show VOICE', (call) => call.id != null, call.show),
    _control(
      'mute',
      'Microphone',
      (call) => call.canMute,
      call.toggleMicrophone,
      keywords: 'mute unmute talk',
      status: changes.map(_microphoneStatus),
      shortcut: 'F8',
    ),
    _control(
      'stop',
      'Stop spoken reply',
      (call) => call.speaking,
      call.interrupt,
    ),
    _control(
      'retry',
      'Retry voice audio',
      (call) => call.phase == VoicePhase.textOnly,
      _retryAudio,
    ),
    _control(
      'end',
      'Hang up VOICE',
      (call) => call.active,
      call.close,
      shortcut: 'F9',
    ),
  ];

  void _retryAudio() => unawaited(call.retryAudio());

  CommandStatus? _microphoneStatus(VoiceCallState call) {
    if (!call.canMute) return null;
    if (!call.muted) return const CommandStatus([PaneSpan('Mute')]);
    if (call.handsFree) return const CommandStatus([PaneSpan('Unmute')]);
    return const CommandStatus([PaneSpan('Talk once')]);
  }

  Command _control(
    String name,
    String title,
    bool Function(VoiceCallState) canRun,
    FutureOr<void> Function() run, {
    String? shortcut,
    String keywords = '',
    Stream<CommandStatus?> status = const Stream.empty(),
  }) => Command(
    id: 'voice.$name',
    title: title,
    description: title,
    group: 'Voice',
    tier: CommandTier.contextual,
    shortcut: shortcut,
    status: status,
    keywords: keywords,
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

  Stream<String> get _modelLabels => _providers.statusStream.map((status) {
    if (status is! ProviderStatusReady) return 'No chat model selected';
    final model = status.model;
    final location = model.ref.providerId == 'local' ? 'Local' : 'Hosted';
    return '$location model · ${model.name}';
  }).distinct();

  Future<PaneActionResult> _start(VoiceMode mode) async {
    return switch (await open(mode)) {
      CommandRejected(:final reason) => PaneRejected(reason),
      CommandShowPane() => const PaneStay(),
      _ => const PaneClose(),
    };
  }
}

extension on SpeechPackState {
  double? get progress =>
      totalBytes > 0 ? (transferredBytes / totalBytes).clamp(0.0, 1.0) : null;

  CommandStatus? get commandStatus => switch (status) {
    SpeechPackStatus.active => _transferStatus(),
    SpeechPackStatus.paused => CommandStatus(const [
      PaneSpan('Download paused', PaneTone.warning),
    ], progress: progress),
    SpeechPackStatus.busy => const CommandStatus([
      PaneSpan('In another window', PaneTone.info),
    ]),
    SpeechPackStatus.failed => const CommandStatus([
      PaneSpan('⚠ Check setup', PaneTone.warning),
    ]),
    SpeechPackStatus.absent || SpeechPackStatus.ready => null,
  };

  CommandStatus _transferStatus() {
    final fraction = progress;
    final label = switch (fraction) {
      null => '↓ Downloading models',
      1 => 'Verifying models…',
      _ => '↓ Models · ${(fraction * 100).round().clamp(0, 99)}%',
    };
    return CommandStatus([PaneSpan(label, PaneTone.info)], progress: fraction);
  }
}

// A narrow palette fits 52 characters plus its cursor and margins.
final _lineBreak = RegExp(r'.{1,52}(?:\s+|$)|.{1,52}', unicode: true);

Iterable<String> _lines(String text) sync* {
  for (final line in const LineSplitter().convert(text)) {
    if (line.isEmpty) yield '';
    for (final match in _lineBreak.allMatches(line)) {
      yield match[0]!.trimRight();
    }
  }
}

String _label(SpeechPackStatus status) => switch (status) {
  SpeechPackStatus.failed => 'Retry download',
  SpeechPackStatus.paused => 'Resume download',
  _ => 'Download and install',
};

@PartOf(AgentsUseCase)
final class _VoiceSetup extends Pane {
  const _VoiceSetup(this.adapter);
  final VoiceCommands adapter;

  @override
  String get title => 'Set up voice calls';
  @override
  PaneFilter get filter => PaneFilter.none;

  @override
  Stream<PaneContent> content(String query) async* {
    final downloads = adapter.downloads;
    await downloads.refreshSpeechPack();
    yield* Rx.combineLatest3(
      downloads.speechPacks,
      adapter.changes.map((state) => state.phase).distinct(),
      adapter._modelLabels,
      _content,
    );
  }

  PaneContent _content(SpeechPackState pack, VoicePhase phase, String model) {
    final downloads = adapter.downloads;
    final status = pack.status;
    final active = status == SpeechPackStatus.active;
    final busy = status == SpeechPackStatus.busy;
    final ready = status == SpeechPackStatus.ready;
    final idle = phase == VoicePhase.idle;
    final size = (pack.totalBytes / 1e6).round();
    final transferred = (pack.transferredBytes / 1e6).floor();
    final verified = '${(pack.verifiedBytes / 1e6).floor()} MB verified';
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
          const PaneNote([
            PaneSpan('Your model receives text and requested excerpts.'),
          ]),
          for (final line in _lines(model)) PaneNote([PaneSpan(line)]),
          if (pack.totalBytes > 0)
            PaneNote([
              PaneSpan(
                ready
                    ? '$size MB installed • ${SpeechVoice.values.length} voices'
                    : 'Up to $size MB to download • $size MB on disk',
              ),
            ]),
          if (busy)
            const PaneNote([
              PaneSpan('Another Bestie window is downloading voice models.'),
            ]),
          if (pack.reason case final reason?)
            for (final line in _lines(reason))
              PaneNote([PaneSpan(line, PaneTone.warning)]),
        ],
        rows: [
          if (ready && idle)
            row('Call VOICE', () => adapter._start(VoiceMode.audio)),
          if (ready && phase == VoicePhase.textOnly)
            row('Retry voice audio', () async {
              if (adapter.state.phase != VoicePhase.textOnly) {
                return const PaneRejected('Voice state changed.');
              }
              adapter._retryAudio();
              return const PaneClose();
            }),
          if (active || busy || status == SpeechPackStatus.paused)
            PaneRow(
              id: 'progress',
              label: 'Voice models · $transferred MB transferred',
              progress: switch (pack.progress) {
                final fraction? => PaneFraction(fraction, label: verified),
                null => PaneIndeterminate(label: verified),
              },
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
          if (idle)
            row(
              'Chat with VOICE by text',
              () => adapter._start(VoiceMode.text),
            ),
          row(
            'Sources and terms',
            () async => PanePush(_VoiceTerms(pack.notices)),
          ),
          if (!active && !busy && idle && status != SpeechPackStatus.absent)
            row(
              ready ? 'Remove voice models' : 'Remove partial files',
              () async => PanePush(_RemoveVoice(adapter.call)),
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
                  final result = await call.removePack();
                  if (result.status == SpeechPackStatus.absent) {
                    return const PanePop();
                  }
                  return PaneRejected(
                    result.reason ?? 'Voice files are in use. Try again later.',
                  );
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
    final lines = _lines(notices).toList();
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
