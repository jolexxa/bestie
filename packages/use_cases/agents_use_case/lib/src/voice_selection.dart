part of 'agents_use_case.dart';

/// The saved voice is resolved when each reply starts, including queued ones.
@PartOf(AgentsUseCase)
final class VoiceSelection {
  const VoiceSelection(this._config, this._address);

  final ConfigRepository _config;
  final ConfigAddress<SpeechVoice> _address;

  SpeechVoice get current => _config.resolve(_address);
  Stream<SpeechVoice> get changes => _config.watch(_address);

  ConfigCommitResult choose(SpeechVoice voice) =>
      _config.commit({_address: ConfigEdit.set(voice)});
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
