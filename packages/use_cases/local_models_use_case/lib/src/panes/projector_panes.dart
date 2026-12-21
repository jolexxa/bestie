import 'package:command_protocol/command_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:local_models_repository/local_models_repository.dart';
import 'package:local_models_use_case/src/local_models_operations.dart';
import 'package:local_models_use_case/src/local_models_use_case.dart';
import 'package:local_models_use_case/src/panes/download_pane.dart';
import 'package:local_models_use_case/src/panes/model_actions.dart';
import 'package:local_models_use_case/src/wording/library_wording.dart';
import 'package:local_models_use_case/src/wording/units.dart';
import 'package:local_server_protocol/local_server_protocol.dart';

String assetSource(LocalModelsOperations operations, LocalGguf asset) =>
    switch (asset.source) {
      DownloadedSource(:final repo) => 'Downloaded from $repo',
      _ => operations.shorten(asset.path),
    };

String _description(LocalProjector projector) {
  final caps = projector.capabilities;
  final modality = switch (caps.hasVisionEncoder) {
    true when caps.hasAudioEncoder == true => 'Vision + audio',
    true => 'Vision',
    _ when caps.hasAudioEncoder == true => 'Audio',
    _ => 'Unknown modality',
  };
  return [
    modality,
    ?projector.quantization,
    bytesLabel(projector.sizeBytes),
  ].join(' · ');
}

String projectorLabel(ProjectorResolution? resolution) {
  final active = resolution?.active;
  if (active != null) {
    final mode = resolution!.selection is AutomaticProjector
        ? 'Automatic'
        : 'Manual';
    return [mode, active.displayName, ?active.quantization].join(' · ');
  }
  return switch (resolution?.selection) {
    DisabledProjector() => 'Disabled',
    SelectedProjector(:final id) =>
      resolution!.match(id) == null ? 'Missing · $id' : 'Incompatible · $id',
    _ => 'Automatic · no unique match',
  };
}

PaneRow projectorRow(
  LocalModelsOperations operations,
  ModelLibrary library,
  LocalProjector projector, {
  ProjectorPlacement? placement,
}) {
  final count = library.usingProjector(projector.id).length;
  return PaneRow(
    id: projector.id,
    label: projector.displayName,
    keywords: '${projector.path} ${projector.quantization ?? ''}',
    trailing: [PaneSpan(_description(projector), PaneTone.muted)],
    detail: [
      if (placement != null)
        PaneSpan('Vision · ${placement.label} · ', PaneTone.info),
      PaneSpan('$count ${count == 1 ? "model" : "models"} · ', PaneTone.muted),
      PaneSpan(assetSource(operations, projector), PaneTone.muted),
    ],
    actions: [
      PaneAction.primary(
        label: 'Details',
        invoke: () async =>
            PanePush(ProjectorDetailsPane(operations, projector)),
      ),
      if (projector.source is DownloadedSource)
        deleteModelAction(operations, projector),
    ],
  );
}

@PartOf(LocalModelsUseCase)
class ProjectorDetailsPane extends Pane {
  ProjectorDetailsPane(this._operations, this.projector);
  final LocalModelsOperations _operations;
  final LocalProjector projector;

  @override
  String get title => projector.displayName;
  @override
  PaneFilter get filter => PaneFilter.none;

  @override
  Stream<PaneContent> content(String query) =>
      _operations.library.map((library) {
        final item = library.assetById(projector.id);
        if (item is! LocalProjector) return const PaneContent.empty();
        final facts = {
          'File': _operations.shorten(item.path),
          'Source': assetSource(_operations, item),
          'Format': _description(item),
          'Vision': ?item.capabilities.visionArchitecture,
          'Audio': ?item.capabilities.audioArchitecture,
          'Output width': ?item.capabilities.outputWidth?.toString(),
          'Fingerprint': item.fingerprint,
          for (final model in library.usingProjector(item.id))
            model.id: model.displayName,
        };
        return PaneContent([
          PaneSection(
            columns: const [PaneColumn(width: 16), PaneColumn()],
            rows: [
              for (final fact in facts.entries)
                PaneRow(
                  id: fact.key,
                  label: library.modelById(fact.key) == null
                      ? fact.key
                      : 'Configured for',
                  cells: [
                    [PaneSpan(fact.value)],
                  ],
                  actions: [
                    if (item.source is DownloadedSource)
                      deleteModelAction(_operations, item),
                  ],
                ),
            ],
          ),
        ]);
      });
}

@PartOf(LocalModelsUseCase)
class ProjectorPickerPane extends Pane {
  ProjectorPickerPane(this._operations, this.modelId);
  final LocalModelsOperations _operations;
  final String modelId;
  @override
  String get title => 'Projector';

  @override
  Stream<PaneContent> content(String query) => _operations.library.map((
    library,
  ) {
    final model = library.modelById(modelId);
    final pairing = library.projectorOf(modelId);
    if (model is! ValidModel || pairing == null) {
      return const PaneContent.empty();
    }
    final selection = pairing.selection;
    final search = model.checkpoint ?? model.displayName;
    return PaneContent([
      PaneSection(
        notes: [
          PaneNote([PaneSpan(projectorLabel(pairing), PaneTone.info)]),
          if (model.profile?.supportsImagePrompts != true)
            const PaneNote([
              PaneSpan(
                'This prompt profile is text-only. The selection stays saved.',
                PaneTone.muted,
              ),
            ]),
        ],
        rows: [
          PaneRow(
            id: 'auto',
            label: 'Automatic',
            glyph: selection is AutomaticProjector ? '●' : '○',
            detail: const [PaneSpan('Use installed matches only')],
            actions: [_choose(const AutomaticProjector())],
          ),
          PaneRow(
            id: 'disabled',
            label: 'Disabled',
            glyph: selection is DisabledProjector ? '●' : '○',
            actions: [_choose(const DisabledProjector())],
          ),
          PaneRow(
            id: 'download',
            label: 'Find a projector',
            glyph: '↓',
            detail: [PaneSpan('Search Hugging Face for $search')],
            actions: [
              PaneAction.primary(
                label: 'Search',
                invoke: () async => PanePush(
                  DownloadPane(operations: _operations, initialQuery: search),
                ),
              ),
            ],
          ),
        ],
      ),
      for (final section in ['Recommended', 'Unverified', 'Incompatible'])
        if (pairing.matches.any((match) => _section(match) == section))
          PaneSection(
            title: section,
            rows: [
              for (final match in pairing.matches)
                if (_section(match) == section) _row(match, selection),
            ],
          ),
    ]);
  });

  String _section(ProjectorMatch match) => switch (match) {
    BundledProjector() || MatchingCheckpoint() => 'Recommended',
    UnverifiedProjector() => 'Unverified',
    IncompatibleProjector() => 'Incompatible',
  };

  PaneRow _row(ProjectorMatch match, ProjectorSelection selection) {
    final projector = match.projector;
    return PaneRow(
      id: projector.id,
      label: projector.displayName,
      glyph: selection is SelectedProjector && selection.id == projector.id
          ? '●'
          : '○',
      trailing: [PaneSpan(_description(projector))],
      detail: [
        switch (match) {
          BundledProjector() => const PaneSpan('Bundled · ', PaneTone.success),
          MatchingCheckpoint() => const PaneSpan(
            'Same checkpoint · ',
            PaneTone.info,
          ),
          UnverifiedProjector() => const PaneSpan(
            'May be incompatible · ',
            PaneTone.warning,
          ),
          IncompatibleProjector(:final reason) => PaneSpan(
            '$reason · ',
            PaneTone.danger,
          ),
        },
        PaneSpan(assetSource(_operations, projector), PaneTone.muted),
      ],
      actions: [
        if (match is! IncompatibleProjector)
          _choose(SelectedProjector(projector.id)),
      ],
    );
  }

  PaneAction _choose(ProjectorSelection choice) => PaneAction.primary(
    label: 'Select',
    invoke: () async =>
        switch (await _operations.selectProjector(modelId, choice)) {
          PreferenceChanged() => const PanePop(),
          PreferenceRejected(:final reason) => PaneRejected(reason),
        },
  );
}
