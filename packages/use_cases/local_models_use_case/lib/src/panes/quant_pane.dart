import 'dart:async';

import 'package:command_protocol/command_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:local_models_repository/local_models_repository.dart';
import 'package:local_models_use_case/src/local_models_operations.dart';
import 'package:local_models_use_case/src/local_models_use_case.dart';
import 'package:local_models_use_case/src/wording/library_wording.dart';
import 'package:local_models_use_case/src/wording/units.dart';

/// One repo's complete quants, each with its size, quality and how well it
/// fits this machine. Compatibility is explained without blocking downloads.
/// Enter queues a download and stays.
@PartOf(LocalModelsUseCase)
class QuantPane extends Pane {
  QuantPane({required LocalModelsOperations operations, required this.repo})
    : _operations = operations;

  final LocalModelsOperations _operations;

  final RepoSummary repo;

  late final Future<RepoResolution> _resolution = _operations.resolve(
    repo.repo,
  );

  /// Cells the size bar spans.
  static const barWidth = 18;

  static const List<PaneColumn> _columns = [
    PaneColumn(title: 'Quant', width: 10),
    PaneColumn(title: 'Size', width: 9, align: PaneAlign.end),
    PaneColumn(title: 'Quality', width: 10),
    PaneColumn(title: 'Fit', width: 10),
    PaneColumn(),
  ];

  @override
  String get title => repo.name;

  @override
  PaneFilter get filter => PaneFilter.none;

  @override
  String get backLabel => 'Back to results';

  @override
  Stream<PaneStatus?> get status => Stream.multi((controller) {
    controller.add(_band(const []));
    unawaited(
      _resolution.then((resolution) {
        if (resolution case final RepoResolved resolved) {
          controller.add(_band(_factsOf(resolved)));
        }
        return controller.close();
      }),
    );
  });

  @override
  Stream<PaneContent> content(String query) =>
      Stream<PaneContent>.multi((controller) {
        StreamSubscription<PaneContent>? listing;
        var cancelled = false;
        controller.add(_reading);
        unawaited(
          _resolution.then((resolution) {
            if (cancelled) return;
            listing = _operations.library
                .map((library) => _contentOf(resolution, library))
                .listen(controller.add);
          }),
        );
        controller.onCancel = () {
          cancelled = true;
          return listing?.cancel();
        };
      });

  PaneStatus _band(List<PaneSpan> facts) => PaneStatus(
    spans: [PaneSpan(repo.owner, PaneTone.muted), ...facts],
  );

  List<PaneSpan> _factsOf(RepoResolved resolved) => [
    for (final fact in [
      if (resolved.architecture case final architecture?)
        PaneSpan(architecture, PaneTone.info),
      if (resolved.parameterCount case final count?)
        PaneSpan('${parametersLabel(count)} params', PaneTone.info),
      if (resolved.contextLength case final context?)
        PaneSpan('${contextLabel(context)} context', PaneTone.muted),
    ]) ...[const PaneSpan(' · ', PaneTone.subtle), fact],
  ];

  static const _reading = PaneContent([
    PaneSection(
      rows: [],
      notes: [
        PaneNote.blank(),
        PaneNote([
          PaneSpan('∷ ', PaneTone.secondary),
          PaneSpan('Reading the repo and its GGUF files…'),
        ]),
        PaneNote([
          PaneSpan(
            '  Checking which quants this machine can run',
            PaneTone.muted,
          ),
        ]),
      ],
    ),
  ]);

  PaneContent _contentOf(RepoResolution resolution, ModelLibrary library) =>
      switch (resolution) {
        RepoResolved(:final quants, :final projectors, :final unrunnable) =>
          PaneContent([
            if (quants.isNotEmpty)
              PaneSection(
                title: projectors.isEmpty ? null : 'Models',
                columns: _columns,
                notes: [
                  if (unrunnable != null) ...[
                    const PaneNote.blank(),
                    ...unrunnableNotes(unrunnable),
                    if (unrunnable is! ProfileUnavailable)
                      const PaneNote([
                        PaneSpan(
                          '  You can still download it, but not select it in '
                          'Installed models.',
                          PaneTone.muted,
                        ),
                      ]),
                    const PaneNote.blank(),
                  ],
                ],
                rows: [
                  for (final quant in quants)
                    _rowOf(quant, library, resolution),
                ],
              ),
            if (projectors.isNotEmpty)
              PaneSection(
                title: 'Projectors',
                rows: [
                  for (final projector in projectors)
                    _projectorRow(projector, library),
                ],
              ),
          ]),
        RepoNotFound(:final repo) => _failed(
          "Hugging Face has no repo called $repo, or it's private.",
          const [],
        ),
        RepoLookupFailed(:final message, :final repo, :final access) => _failed(
          "Couldn't read the repo from Hugging Face.",
          [
            PaneNote([
              PaneSpan(
                '  ${access?.guidance(repo) ?? message}',
                PaneTone.muted,
              ),
            ]),
          ],
        ),
        RepoNoQuants(:final reason) => _failed(
          "There's nothing in this repo to download.",
          unrunnableNotes(reason),
        ),
      };

  static PaneContent _failed(String headline, List<PaneNote> explanation) =>
      PaneContent([
        PaneSection(
          rows: const [],
          notes: [
            const PaneNote.blank(),
            PaneNote([
              const PaneSpan('✕ ', PaneTone.danger),
              PaneSpan(headline, PaneTone.danger),
            ]),
            if (explanation.isNotEmpty) const PaneNote.blank(),
            ...explanation,
          ],
        ),
      ]);

  PaneRow _projectorRow(RepoProjector item, ModelLibrary library) {
    final standing = _standingOf(item, library);
    return PaneRow(
      id: item.downloadId,
      label: item.label,
      detail: [PaneSpan(item.repo, PaneTone.muted)],
      trailing: [
        ?standing,
        if (standing != null) const PaneSpan(' · '),
        PaneSpan(bytesLabel(item.sizeBytes)),
      ],
      actions: [
        if (standing == null)
          PaneAction.primary(
            label: 'Download projector',
            invoke: () => _download(item),
          ),
      ],
    );
  }

  PaneRow _rowOf(RepoQuant quant, ModelLibrary library, RepoResolved resolved) {
    final memory = _operations.memoryBytes;
    final standing = _standingOf(quant, library);
    final share = quant.sizeBytes / (memory * ModelFit.tightShare);
    final filled = (barWidth * share).round().clamp(1, barWidth);
    final tier = switch (quant.tier) {
      final tier? => tierSpan(tier),
      null => const PaneSpan('unknown', PaneTone.muted),
    };
    return PaneRow(
      id: quant.downloadId,
      label: quant.label,
      labelTone: standing == null ? PaneTone.plain : PaneTone.muted,
      cells: [
        [
          PaneSpan(
            bytesLabel(quant.sizeBytes),
            standing == null ? PaneTone.plain : PaneTone.muted,
          ),
        ],
        [if (standing == null) tier else PaneSpan(tier.text, PaneTone.muted)],
        [
          standing ??
              fitSpan(
                ModelFit.estimate(
                  modelBytes: quant.sizeBytes,
                  availableBytes: memory,
                ),
              ),
        ],
        [
          PaneSpan('━' * filled, standing == null ? tier.tone : PaneTone.muted),
          PaneSpan('─' * (barWidth - filled), PaneTone.subtle),
        ],
      ],
      actions: [
        if (standing == null)
          PaneAction.primary(
            label: 'Download',
            invoke: () async {
              if (resolved.companions(quant).isEmpty) return _download(quant);
              return PanePush(DownloadChoicePane(_operations, resolved, quant));
            },
          ),
      ],
    );
  }

  /// Where the library already has [quant], or null when it doesn't.
  static PaneSpan? _standingOf(RepoDownload quant, ModelLibrary library) {
    return switch (library.standingOf(quant.downloadId)) {
      DownloadStanding.installed => const PaneSpan('installed', PaneTone.muted),
      DownloadStanding.queued => const PaneSpan('queued', PaneTone.loading),
      DownloadStanding.available => null,
    };
  }

  Future<PaneActionResult> _download(RepoDownload item) async =>
      _feedback(_operations, await _operations.download(item));
}

@PartOf(LocalModelsUseCase)
class DownloadChoicePane extends Pane {
  DownloadChoicePane(this._operations, this.repo, this.model);
  final LocalModelsOperations _operations;
  final RepoResolved repo;
  final RepoQuant model;

  @override
  String get title => 'Download ${model.label}';
  @override
  PaneFilter get filter => PaneFilter.none;

  @override
  Stream<PaneContent> content(String query) => _operations.library.map((
    library,
  ) {
    final recommended = repo.recommendation(model);
    final options = repo.companions(model);
    return PaneContent([
      PaneSection(
        notes: [
          PaneNote([
            PaneSpan(
              '${model.repo} · ${model.label} · ${bytesLabel(model.sizeBytes)}',
            ),
          ]),
          const PaneNote([
            PaneSpan(
              'New download size excludes installed and queued files.',
              PaneTone.muted,
            ),
          ]),
          const PaneNote([
            PaneSpan(
              'Projectors are optional and require a vision profile.',
              PaneTone.muted,
            ),
          ]),
        ],
        rows: [
          if (recommended == null) _choice(library, null),
          for (final item in options)
            _choice(library, item, recommended: item == recommended),
          if (recommended != null) _choice(library, null),
        ],
      ),
    ]);
  });

  PaneRow _choice(
    ModelLibrary library,
    RepoProjector? projector, {
    bool recommended = false,
  }) {
    final bytes = library.additionalBytes([model, ?projector]);
    return PaneRow(
      id: projector?.downloadId ?? model.downloadId,
      label: projector == null ? 'Model only' : 'Model + ${projector.label}',
      trailing: [PaneSpan(bytesLabel(bytes), PaneTone.info)],
      detail: [
        if (recommended) const PaneSpan('Recommended · ', PaneTone.success),
        if (projector != null) ...[
          PaneSpan(
            'Projector ${bytesLabel(projector.sizeBytes)}',
            PaneTone.muted,
          ),
          if (QuantPane._standingOf(projector, library)
              case final standing?) ...[
            const PaneSpan(' · '),
            standing,
          ],
        ],
      ],
      actions: [
        PaneAction.primary(
          label: 'Download',
          invoke: () => _confirm(projector),
        ),
      ],
    );
  }

  Future<PaneActionResult> _confirm(RepoProjector? projector) async {
    if (projector == null) {
      return _feedback(
        _operations,
        await _operations.download(model),
        pop: true,
      );
    }
    final result = await _operations.downloadBundle(model, projector);
    final feedback = _feedback(
      _operations,
      result.projector ?? result.model,
      pop: true,
    );
    if (result.projector != null && feedback is PaneRejected) {
      return PaneRejected('Model queued. Projector failed. ${feedback.reason}');
    }
    return feedback;
  }
}

PaneActionResult _feedback(
  LocalModelsOperations operations,
  DownloadRequestResult result, {
  bool pop = false,
}) => switch (result) {
  DownloadAccepted() ||
  DownloadAlreadyQueued() => pop ? const PanePop() : const PaneStay(),
  DownloadOwnedElsewhere() => const PaneRejected(
    'Another Bestie window is downloading this file.',
  ),
  DownloadTargetOccupied(:final path) => PaneRejected(
    "A file bestie didn't download is already at "
    '${operations.shorten(path)}',
  ),
  DownloadRejected(:final reason) => PaneRejected(switch (reason) {
    InvalidRepoId(:final repo) => '$repo is not a repo bestie can fetch',
    InvalidFilePath(:final path) => '$path would land outside the repo',
    NoDownloadFiles() => 'This download has no files to download',
  }),
  DownloadsUnavailable() => PaneRejected(
    downloadsUnavailableReason(
      operations.currentLibrary.downloadsStatus,
    ),
  ),
};
