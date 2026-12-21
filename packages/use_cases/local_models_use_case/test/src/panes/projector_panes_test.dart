import 'package:command_protocol/command_protocol.dart';
import 'package:local_models_repository/local_models_repository.dart';
import 'package:local_models_use_case/src/local_models_operations.dart';
import 'package:local_models_use_case/src/panes/download_pane.dart';
import 'package:local_models_use_case/src/panes/model_details_pane.dart';
import 'package:local_models_use_case/src/panes/projector_panes.dart';
import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

import '../../helpers/fixtures.dart';

void main() {
  final model = supportedModel();
  const projector = LocalProjector(
    id: 'vision',
    file: IndexedFile(
      path: '/models/mmproj.gguf',
      size: 1234,
      modifiedMicros: 0,
    ),
    displayName: 'Vision',
    fingerprint: 'abc',
    source: DownloadedSource(
      downloadId: 'org/name:mmproj.gguf',
      repo: 'org/name',
      file: 'mmproj.gguf',
    ),
    capabilities: ProjectorCapabilities(
      hasVisionEncoder: true,
      visionArchitecture: 'merger',
    ),
    quantization: 'F16',
  );
  final external = projector.withSource(const ScannedSource(root: '/models'));
  const pairing = ProjectorResolution(
    selection: AutomaticProjector(),
    active: projector,
    matches: [BundledProjector(projector)],
  );
  final library = ModelLibrary(
    models: [model],
    projectors: const [projector],
    pairings: {model.id: pairing},
  );
  late MockLocalModelsOperations ops;
  setUp(() {
    ops = MockLocalModelsOperations();
    stubOperations(ops, currentLibrary: library);
  });
  Future<Pane> open(PaneRow row, [PaneKey key = const PrimaryKey()]) async =>
      (await actionOf(row, key).invoke() as PanePush).pane;

  test(
    'opens model-specific choices, search and disabling from details',
    () async {
      final details = ModelDetailsPane(operations: ops, localId: model.id);
      final row = rowById(await details.content('').first, 'Projector');
      expect(spansText(row.cells.single), 'Automatic · Vision · F16');
      final picker = await open(row);
      expect(picker.title, 'Projector');
      final content = await picker.content('').first;
      expect(content.sections.last.title, 'Recommended');
      expect(
        spansText(rowById(content, projector.id).detail),
        contains('Bundled'),
      );
      final search = await open(rowById(content, 'download')) as DownloadPane;
      expect(search.initialQuery, model.displayName);
      expect(search.placeholder, contains(model.displayName));
      await search.dispose();
      when(
        () => ops.selectProjector(model.id, const AutomaticProjector()),
      ).thenAnswer((_) async => const PreferenceRejected('gone'));
      expect(
        await rowById(content, 'auto').actions.single.invoke(),
        isA<PaneRejected>(),
      );
      when(
        () => ops.selectProjector(model.id, const DisabledProjector()),
      ).thenAnswer((_) async => const PreferenceChanged());
      expect(
        await rowById(content, 'disabled').actions.single.invoke(),
        isA<PanePop>(),
      );
    },
  );
  test(
    'shows provenance and affected models before deleting owned files',
    () async {
      final row = projectorRow(
        ops,
        library,
        projector,
        placement: ProjectorPlacement.gpu,
      );
      expect(
        spansText(row.detail),
        'Vision · GPU · 1 model · Downloaded from org/name',
      );
      final info = await open(row);
      expect(info.title, projector.displayName);
      expect(info.filter, PaneFilter.none);
      expect((await info.content('').first).rows.last.label, 'Configured for');
      final confirmation = await open(row, const CharKey('d'));
      expect(
        (await confirmation.content('').first).sections.single.notes.map(
          noteText,
        ),
        contains('Configured for Qwen 3 8B'),
      );
      expect(actionLabels(projectorRow(ops, library, external)), ['Details']);
    },
  );
  test(
    'shows missing choices and blocks incompatible projectors',
    () async {
      const unavailable = ProjectorResolution(
        selection: SelectedProjector('gone'),
        matches: [IncompatibleProjector(projector, 'No vision encoder')],
      );
      stubOperations(
        ops,
        currentLibrary: ModelLibrary(
          models: [model],
          pairings: {model.id: unavailable},
        ),
      );
      final content = await ProjectorPickerPane(
        ops,
        model.id,
      ).content('').first;
      expect(noteText(content.sections.first.notes.first), 'Missing · gone');
      expect(rowById(content, projector.id).actions, isEmpty);
    },
  );
}
