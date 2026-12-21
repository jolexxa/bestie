import 'dart:async';

import 'package:built_in_server_repository/built_in_server_repository.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:local_models_repository/local_models_repository.dart';
import 'package:local_models_use_case/src/local_models_operations.dart';
import 'package:local_models_use_case/src/local_models_use_case.dart';
import 'package:local_models_use_case/src/panes/model_actions.dart';
import 'package:local_models_use_case/src/panes/projector_panes.dart';
import 'package:local_models_use_case/src/wording/library_wording.dart';
import 'package:local_models_use_case/src/wording/units.dart';
import 'package:rxdart/rxdart.dart';

/// Everything bestie read from one model's GGUF header, where the file came
/// from, and how the server runs it.
@PartOf(LocalModelsUseCase)
class ModelDetailsPane extends Pane {
  ModelDetailsPane({
    required LocalModelsOperations operations,
    required this.localId,
  }) : _operations = operations;

  final LocalModelsOperations _operations;

  final String localId;

  static const List<PaneColumn> _columns = [
    PaneColumn(width: 16),
    PaneColumn(),
  ];

  @override
  String get title =>
      _operations.currentLibrary.modelById(localId)?.displayName ?? localId;

  @override
  PaneFilter get filter => PaneFilter.none;

  @override
  Stream<PaneStatus?> get status =>
      Rx.combineLatest2(_operations.inUseIds, _operations.server, _bandOf);

  @override
  Stream<PaneContent> content(String query) => Rx.combineLatest2(
    _operations.library,
    _operations.inUseIds,
    (library, running) => switch (library.modelById(localId)) {
      null => const PaneContent([
        PaneSection(
          rows: [],
          notes: [
            PaneNote.blank(),
            PaneNote([
              PaneSpan(
                'This model is no longer in the library.',
                PaneTone.muted,
              ),
            ]),
          ],
        ),
      ]),
      final model => PaneContent([
        PaneSection(
          columns: _columns,
          rows: _rowsOf(
            model,
            library.projectorOf(localId),
            inUse: running == localId,
          ),
        ),
      ]),
    },
  );

  PaneStatus? _bandOf(String? running, BuiltInServerStatus server) =>
      switch (server) {
        _ when running != localId => null,
        ServerServing(
          localId: final loaded,
          :final contextSize,
          :final maxAgents,
          :final deviceBytes,
          :final ready,
        )
            when loaded == localId =>
          PaneStatus(
            glyph: '●',
            glyphTone: PaneTone.success,
            spans: [
              const PaneSpan('In use', PaneTone.success),
              if (ready.supportsImages)
                PaneSpan(
                  ' · vision on ${ready.placement!.label}',
                  PaneTone.info,
                ),
              const PaneSpan(' · fitted to ', PaneTone.muted),
              PaneSpan('ctx ${groupedLabel(contextSize)}', PaneTone.info),
              PaneSpan(' with $maxAgents agents', PaneTone.muted),
              PaneSpan(
                ' · ${bytesLabel(deviceBytes)} on the device',
                PaneTone.muted,
              ),
            ],
          ),
        ServerLoading(localId: final loading, :final progress)
            when loading == localId =>
          PaneStatus(
            glyph: '◑',
            glyphTone: PaneTone.loading,
            spans: const [PaneSpan('Loading')],
            progress: PaneFraction(progress),
          ),
        _ => const PaneStatus(
          glyph: '○',
          spans: [PaneSpan('Selected', PaneTone.muted)],
        ),
      };

  List<PaneRow> _rowsOf(
    LocalModel model,
    ProjectorResolution? pairing, {
    required bool inUse,
  }) {
    final actions = modelActions(
      _operations,
      model,
      inUse: inUse,
      useLabel: 'Use this model',
    ).where((action) => action.key != const CharKey('i')).toList();
    final facts = <String, PaneSpan>{
      'Name': PaneSpan(model.displayName),
      'File': PaneSpan(
        _operations.shorten(model.path),
        PaneTone.muted,
      ),
      'Source': PaneSpan(_sourceOf(model.source)),
      ...switch (model) {
        final ValidModel supported => _supportedFacts(supported),
        UnsupportedModel(:final reason, :final sizeBytes) => {
          'Size': PaneSpan(bytesLabel(sizeBytes)),
          'Problem': PaneSpan(unsupportedLabel(reason), PaneTone.warning),
        },
      },
    };
    PaneRow fact(String label, PaneSpan value, {List<PaneAction>? choices}) =>
        PaneRow(
          id: label,
          label: label,
          labelTone: PaneTone.secondary,
          cells: [
            [value],
          ],
          actions: choices ?? actions,
        );
    return [
      for (final entry in facts.entries) fact(entry.key, entry.value),
      if (model is ValidModel)
        fact(
          'Projector',
          PaneSpan(projectorLabel(pairing)),
          choices: [
            PaneAction.primary(
              label: 'Choose projector',
              invoke: () async =>
                  PanePush(ProjectorPickerPane(_operations, localId)),
            ),
          ],
        ),
      fact('Fingerprint', PaneSpan(model.fingerprint)),
    ];
  }

  static Map<String, PaneSpan> _supportedFacts(ValidModel model) => {
    'Architecture': PaneSpan(
      '${model.architecture.identifier} → '
      '${model.profile?.displayName ?? 'Choose a'} prompt format'
      '${model.resolution is SelectedProfile ? ' (manual)' : ''}',
    ),
    if (model.parameterCount case final count?)
      'Parameters': PaneSpan(parametersLabel(count), PaneTone.info),
    'Quant': PaneSpan(
      '${model.quant.label} · ${bytesLabel(model.sizeBytes)}',
    ),
    'Trained context': PaneSpan('${groupedLabel(model.contextLength)} tokens'),
    'Reasoning': PaneSpan(reasoningLabel(model.reasoning)),
    if (samplingLabel(model.sampling) case final sampling?)
      'Sampling': PaneSpan(sampling),
  };

  String _sourceOf(ModelSource source) => switch (source) {
    DownloadedSource(:final repo) => 'Hugging Face · $repo',
    ScannedSource(:final root) => 'Your folder · ${_operations.shorten(root)}',
    UntrackedSource() => "Bestie's models folder · not downloaded by bestie",
  };
}
