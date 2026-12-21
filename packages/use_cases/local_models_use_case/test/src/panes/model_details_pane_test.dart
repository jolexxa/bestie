import 'package:built_in_server_repository/built_in_server_repository.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:local_models_repository/local_models_repository.dart';
import 'package:local_models_use_case/src/panes/model_details_pane.dart';
import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:test/test.dart';

import '../../helpers/fixtures.dart';

void main() {
  late MockLocalModelsOperations operations;
  final ready = serving();

  void showing(
    ModelLibrary library, {
    String? running,
    BuiltInServerStatus server = const ServerStarting(),
  }) => stubOperations(
    operations,
    currentLibrary: library,
    inUseId: running,
    server: Stream.value(server),
  );

  setUp(() => operations = MockLocalModelsOperations());

  ModelDetailsPane pane([String localId = 'qwen3-8b']) =>
      ModelDetailsPane(operations: operations, localId: localId);

  Map<String, String> factsOf(PaneContent content) => {
    for (final row in content.rows) row.label: spansText(row.cells.single),
  };

  test('is titled by the model, or its id once it is gone', () {
    showing(ModelLibrary(models: [supportedModel()]));
    expect(pane().title, 'Qwen 3 8B');
    expect(pane('gone').title, 'gone');
    expect(pane().filter, PaneFilter.none);
  });

  test('lists everything bestie read from a runnable GGUF', () async {
    showing(ModelLibrary(models: [supportedModel()]));
    final content = await pane().content('').first;
    expect(content.sections.single.columns.first.width, 16);
    expect(factsOf(content), {
      'Name': 'Qwen 3 8B',
      'File': '~/.bestie/models/qwen3-8b-q4_k_m.gguf',
      'Source': 'Hugging Face · lmstudio-community/Qwen3-8B-GGUF',
      'Architecture': 'qwen3 → Qwen 3 prompt format',
      'Parameters': '8.2B',
      'Quant': 'Q4_K_M · 4.68 GB',
      'Trained context': '40,960 tokens',
      'Reasoning': 'On by default · can be turned off',
      'Sampling': 'temp 0.6 · top_p 0.95 · top_k 20 (from the GGUF)',
      'Projector': 'Automatic · no unique match',
      'Fingerprint': '3fa9c2d1',
    });
  });

  test('leaves out what the GGUF does not say', () async {
    showing(
      ModelLibrary(
        models: [
          supportedModel(
            parameterCount: null,
            sampling: const ModelSamplingDefaults(),
            source: const ScannedSource(root: '$homeDir/models'),
          ),
        ],
      ),
    );
    final facts = factsOf(await pane().content('').first);
    expect(facts.keys, isNot(contains('Parameters')));
    expect(facts.keys, isNot(contains('Sampling')));
    expect(facts['Source'], 'Your folder · ~/models');
  });

  test('says a hand-placed file was not downloaded by bestie', () async {
    showing(
      ModelLibrary(
        models: [
          supportedModel(
            source: const UntrackedSource(root: '$homeDir/.bestie/models'),
          ),
        ],
      ),
    );
    expect(
      factsOf(await pane().content('').first)['Source'],
      "Bestie's models folder · not downloaded by bestie",
    );
  });

  test('says why an unsupported GGUF cannot run', () async {
    showing(ModelLibrary(models: [unsupportedModel()]));
    final facts = factsOf(await pane('granite').content('').first);
    expect(facts, {
      'Name': 'granite-4.0-h-micro',
      'File': '~/models/granite-4.0-h-micro.gguf',
      'Source': 'Your folder · ~/models',
      'Size': '1.97 GB',
      'Problem': 'Not supported: the header has no general.architecture',
      'Fingerprint': '77aa0011',
    });
  });

  test('every row offers using and deleting the model, not details', () async {
    showing(ModelLibrary(models: [supportedModel()]));
    final content = await pane().content('').first;
    for (final row in content.rows.where((row) => row.id != 'Projector')) {
      expect(actionLabels(row), ['Use this model', 'Delete']);
    }
  });

  test('a model in use can only be deleted from its details', () async {
    showing(ModelLibrary(models: [supportedModel()]), running: 'qwen3-8b');
    final content = await pane().content('').first;
    expect(content.rows.first.actions.map((action) => action.label), [
      'Delete',
    ]);
  });

  test('says when the model has left the library', () async {
    showing(readyLibrary);
    final content = await pane().content('').first;
    expect(content.rows, isEmpty);
    expect(content.sections.single.notes.map(noteText), [
      '',
      'This model is no longer in the library.',
    ]);
  });

  group('band', () {
    test('is empty for a model not in use', () async {
      showing(ModelLibrary(models: [supportedModel()]), server: ready);
      expect(await pane().status.first, isNull);
    });

    test('says how the server fitted the model in use', () async {
      showing(
        ModelLibrary(models: [supportedModel()]),
        running: 'qwen3-8b',
        server: ready,
      );
      final band = await pane().status.first;
      expect(band!.glyph, '●');
      expect(
        spansText(band.spans),
        'In use · fitted to ctx 32,768 with 4 agents · 6.10 GB on the device',
      );
    });

    test('shows where the running vision projector is loaded', () async {
      showing(
        ModelLibrary(models: [supportedModel()]),
        running: 'qwen3-8b',
        server: serving(
          identity: const LocalLoadIdentity(
            localId: 'qwen3-8b',
            profileId: ModelProfileId.qwen4exp,
            revision: '1',
            projector: ProjectorIdentity(id: 'vision', revision: '2'),
          ),
          placement: ProjectorPlacement.cpu,
        ),
      );
      expect(
        spansText((await pane().status.first)!.spans),
        contains('vision on CPU'),
      );
    });

    test('marks a selection while the server serves another model', () async {
      showing(
        ModelLibrary(models: [supportedModel()]),
        running: 'qwen3-8b',
        server: serving(localId: 'other'),
      );
      expect(spansText((await pane().status.first)!.spans), 'Selected');
    });

    test('reports loading until the model is ready', () async {
      showing(
        ModelLibrary(models: [supportedModel()]),
        running: 'qwen3-8b',
        server: const ServerLoading(localId: 'qwen3-8b', progress: 0.5),
      );
      expect(spansText((await pane().status.first)!.spans), 'Loading');
    });
  });
}
