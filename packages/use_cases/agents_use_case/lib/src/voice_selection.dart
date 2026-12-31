part of 'agents_use_case.dart';

/// Resolve both settings when each reply starts, including queued ones.
@PartOf(AgentsUseCase)
final class VoiceSelection {
  const VoiceSelection(
    this._config, {
    required ConfigAddress<SpeechVoice> voice,
    required ConfigAddress<double> speed,
  }) : _voice = voice,
       _speed = speed;

  final ConfigRepository _config;
  final ConfigAddress<SpeechVoice> _voice;
  final ConfigAddress<double> _speed;

  SpeechVoice get current => _config.resolve(_voice);
  Stream<SpeechVoice> get changes => _config.watch(_voice);
  double get speed => _config.resolve(_speed);
  Stream<double> get speedChanges => _config.watch(_speed);

  ConfigCommitResult choose(SpeechVoice voice) =>
      _config.commit({_voice: ConfigEdit.set(voice)});

  ConfigCommitResult setSpeed(double speed) =>
      _config.commit({_speed: ConfigEdit.set(speed)});
}

extension on SpeechVoice {
  String get region => switch (locale) {
    'en-gb' => 'UK',
    'en-us' => 'US',
    _ => 'Character',
  };

  String get keywords => switch (locale) {
    'en-gb' => '$label UK British English $locale',
    'en-us' => '$label US American English $locale',
    _ => '$label $locale',
  };
}

@PartOf(AgentsUseCase)
final class _VoicePicker extends Pane {
  const _VoicePicker(this._selection);

  final VoiceSelection _selection;

  @override
  String get title => 'Choose voice';

  @override
  String get placeholder => 'Search by name or region';

  @override
  Stream<PaneContent> content(String query) => _selection.changes.map(
    (current) => PaneContent([
      PaneSection(
        notes: const [
          PaneNote([PaneSpan('Changes apply to the next spoken reply.')]),
        ],
        rows: [
          _row(current, selected: true),
          for (final voice in SpeechVoice.values)
            if (voice != current) _row(voice, selected: false),
        ],
      ),
    ]),
  );

  PaneRow _row(SpeechVoice voice, {required bool selected}) => PaneRow(
    id: voice.id,
    label: voice.label,
    glyph: selected ? '●' : '○',
    trailing: [PaneSpan(voice.region)],
    keywords: voice.keywords,
    actions: [
      PaneAction.primary(
        label: 'Select',
        invoke: () async => switch (_selection.choose(voice)) {
          ConfigCommitted() => const PaneClose(),
          ConfigCommitFailed(:final message) => PaneRejected(message),
        },
      ),
    ],
  );
}

extension on double {
  String get speedNumber => this == round() ? round().toString() : toString();
  String get speedLabel => '$speedNumber×';
  String get speedKeywords => this == SpeechOutput.normalSpeed
      ? '${speedNumber}x normal'
      : '${speedNumber}x';
}

@PartOf(AgentsUseCase)
final class _SpeedPicker extends Pane {
  const _SpeedPicker(this._selection);

  final VoiceSelection _selection;
  static const _presets = <double>[
    SpeechOutput.minimumSpeed,
    0.9,
    SpeechOutput.normalSpeed,
    1.1,
    1.25,
    1.5,
    1.75,
    SpeechOutput.maximumSpeed,
  ];

  @override
  String get title => 'Speaking speed';

  @override
  String get placeholder => 'Choose a speed';

  @override
  Stream<PaneContent> content(String query) => _selection.speedChanges.map(
    (current) => PaneContent([
      PaneSection(
        notes: const [
          PaneNote([PaneSpan('Changes apply to the next spoken reply.')]),
        ],
        rows: [
          _row(current, selected: true),
          for (final speed in _presets)
            if (speed != current) _row(speed, selected: false),
        ],
      ),
    ]),
  );

  PaneRow _row(double speed, {required bool selected}) => PaneRow(
    id: 'speed.$speed',
    label: speed.speedLabel,
    glyph: selected ? '●' : '○',
    trailing: [
      if (speed == SpeechOutput.normalSpeed) const PaneSpan('Normal'),
    ],
    keywords: speed.speedKeywords,
    actions: [
      PaneAction.primary(
        label: 'Select',
        invoke: () async => switch (_selection.setSpeed(speed)) {
          ConfigCommitted() => const PaneClose(),
          ConfigCommitFailed(:final message) => PaneRejected(message),
        },
      ),
    ],
  );
}
