import 'package:hugging_face_client/hugging_face_client.dart';
import 'package:local_models_repository/local_models_repository.dart';
import 'package:local_models_repository/src/repo_resolver.dart';
import 'package:mocktail/mocktail.dart';
import 'package:model_profiles/model_profiles.dart';
import 'package:test/test.dart';

import 'support/fixtures.dart';

class _MockHub extends Mock implements HubClient {}

SiblingInfo _lfs(String path, int size) => SiblingInfo(
  relativeFilename: path,
  lfs: LfsInfo(sha256: 'sha-$path', size: size),
);

HfModel _model(
  List<SiblingInfo> siblings, {
  String? architecture = 'qwen3',
  String? sha = 'abc123',
  String? chatTemplate = qwen3Template,
  String id = 'org/Model-GGUF',
  String? pipelineTag,
}) => HfModel(
  id: id,
  pipelineTag: pipelineTag,
  sha: sha,
  siblings: siblings,
  gguf: architecture == null
      ? null
      : HfGgufInfo(
          total: 1700000000,
          architecture: architecture,
          contextLength: 40960,
          chatTemplate: chatTemplate,
        ),
);

void main() {
  late _MockHub hub;
  late RepoResolver resolver;

  setUpAll(() => registerFallbackValue(RepoId.tryParse('a/b')));

  setUp(() {
    hub = _MockHub();
    resolver = RepoResolver(hub);
    when(
      () => hub.resolveFileUrl(
        any(),
        any(),
        revision: any(named: 'revision'),
      ),
    ).thenAnswer((invocation) {
      final id = invocation.positionalArguments[0] as RepoId;
      final file = invocation.positionalArguments[1] as String;
      final revision = invocation.namedArguments[#revision] as String;
      return Uri.parse(
        'https://hf.test/${id.fullName}/resolve/$revision/$file',
      );
    });
  });

  void hubAnswers(HfRepoResult result) =>
      when(() => hub.getModel(any())).thenAnswer((_) async => result);

  Future<RepoResolution> resolve() => resolver.resolve('org/Model-GGUF');

  const first = 'Qwen4-35B-A3B-UD-IQ2_XXS-00001-of-00002.gguf';
  const table = 'Qwen4-35B-A3B-engram-IQ4_NL.gguf';

  test(
    'pairs a standalone engram with the matching incomplete model',
    () async {
      hubAnswers(
        HfRepoResolved(
          _model([_lfs(table, 120), _lfs(first, 130)], architecture: null),
        ),
      );
      final resolved = await resolve() as RepoResolved;
      final quant = resolved.quants.single;
      expect(quant.label, 'IQ2_XXS');
      expect(quant.sizeBytes, 250);
      expect(quant.files.map((f) => f.path), [first, table]);
      expect(quant.files.last.sha256, 'sha-$table');
    },
  );

  test('does not guess among tables, folders or incomplete models', () async {
    for (final siblings in [
      [table],
      [first, 'other/$table'],
      [first, 'Different-engram-IQ4_NL.gguf'],
      [first, table, 'Qwen4-35B-A3B-engram-BF16.gguf'],
      [first, table, 'Qwen4-35B-A3B-UD-Q4_K_M-00001-of-00002.gguf'],
    ]) {
      hubAnswers(
        HfRepoResolved(_model([for (final f in siblings) _lfs(f, 100)])),
      );
      expect(await resolve(), isA<RepoNoQuants>(), reason: siblings.toString());
    }
  });

  test('prefers numbered shards when an optional table is present', () async {
    const second = 'Qwen4-35B-A3B-UD-IQ2_XXS-00002-of-00002.gguf';
    hubAnswers(
      HfRepoResolved(
        _model([_lfs(table, 120), _lfs(second, 100), _lfs(first, 130)]),
      ),
    );
    final resolved = await resolve() as RepoResolved;
    expect(resolved.quants.single.files.map((f) => f.path), [first, second]);
  });

  test('offers the complete Qwen4 model without draft weights', () async {
    hubAnswers(
      HfRepoResolved(
        _model(
          [
            _lfs('MTP/dflash-Qwen4-Q4_K_M.gguf', 20),
            _lfs('MTP/mtp-Qwen4-Q8_0.gguf', 50),
            _lfs('UD-Q4_K_M/Qwen4-UD-Q4_K_M-00002-of-00002.gguf', 100),
            _lfs('UD-Q4_K_M/Qwen4-UD-Q4_K_M-00001-of-00002.gguf', 200),
          ],
          architecture: 'qwen4exp',
          pipelineTag: 'image-text-to-text',
          chatTemplate: '<|im_start|>system {{ reasoning_effort }}<|im_end|>',
        ),
      ),
    );

    final resolved = await resolve() as RepoResolved;
    expect(resolved.profile, ModelProfileId.qwen4exp);
    expect(resolved.unrunnable, isNull);
    final quant = resolved.quants.single;
    expect(quant.type, QuantType.q4KMedium);
    expect(quant.sizeBytes, 300);
    expect(quant.files.first.path, endsWith('00001-of-00002.gguf'));
  });

  test('lists the quants it can run, smallest first', () async {
    hubAnswers(
      HfRepoResolved(
        _model([
          const SiblingInfo(relativeFilename: 'README.md', size: 10),
          _lfs('Model-Q8_0.gguf', 800),
          _lfs('Model-Q4_K_M.gguf', 400),
          _lfs('mmproj-Model-f16.gguf', 50),
          const SiblingInfo(relativeFilename: 'Model-Q6_K.gguf', size: 600),
        ]),
      ),
    );

    final resolved = await resolve() as RepoResolved;

    expect(resolved.repo, 'org/Model-GGUF');
    expect(resolved.revision, 'abc123');
    expect(resolved.architecture, 'qwen3');
    expect(resolved.profile, ModelProfileId.qwen3);
    expect(resolved.contextLength, 40960);
    expect(resolved.parameterCount, 1700000000);
    expect(resolved.quants.map((quant) => quant.label), [
      'Q4_K_M',
      'Q6_K',
      'Q8_0',
    ]);
    final smallest = resolved.quants.first;
    expect(smallest.type, QuantType.q4KMedium);
    expect(smallest.downloadId, 'org/Model-GGUF:Model-Q4_K_M.gguf');
    expect(resolved.projectors.single.quantization, 'F16');
    expect(smallest.sizeBytes, 400);
    final file = smallest.files.single;
    expect(file.path, 'Model-Q4_K_M.gguf');
    expect(file.sha256, 'sha-Model-Q4_K_M.gguf');
    expect(
      file.url,
      Uri.parse(
        'https://hf.test/org/Model-GGUF/resolve/abc123/Model-Q4_K_M.gguf',
      ),
    );
    expect(resolved.quants[1].files.single.sha256, isNull);
  });

  test('lists standalone projectors with pinned paths and hashes', () async {
    const names = [
      'mmproj-F16.gguf',
      'nested/Ministral-BF16-MMPROJ.gguf',
      'InternVL.mmproj-Q8_0.gguf',
      'custom-mmproj.gguf',
    ];
    hubAnswers(
      HfRepoResolved(
        _model([
          for (final name in names) _lfs(name, 123),
          _lfs('mmproj-X-00001-of-00002.gguf', 50),
        ], architecture: 'clip'),
      ),
    );
    final result = await resolve() as RepoResolved;
    expect(result.quants, isEmpty);
    expect(result.unrunnable, isNull);
    expect(result.projectors.map((p) => p.label), names);
    for (final file in result.projectors.expand((p) => p.files)) {
      expect(file.url.path, endsWith('/abc123/${file.path}'));
      expect(file.sha256, 'sha-${file.path}');
    }
  });

  test('groups split files into one quant', () async {
    hubAnswers(
      HfRepoResolved(
        _model([
          _lfs('Q8_0/Model-Q8_0-00002-of-00002.gguf', 300),
          _lfs('Q8_0/Model-Q8_0-00001-of-00002.gguf', 500),
        ], sha: null),
      ),
    );

    final quant = (await resolve() as RepoResolved).quants.single;

    expect(quant.label, 'Q8_0');
    expect(quant.sizeBytes, 800);
    expect(quant.files.map((file) => file.path), [
      'Q8_0/Model-Q8_0-00001-of-00002.gguf',
      'Q8_0/Model-Q8_0-00002-of-00002.gguf',
    ]);
    expect(quant.files.first.url.path, contains('/resolve/main/'));
  });

  test('drops quants with a missing or unsized file', () async {
    hubAnswers(
      HfRepoResolved(
        _model([
          _lfs('Model-Q8_0-00001-of-00002.gguf', 500),
          const SiblingInfo(relativeFilename: 'Model-Q6_K.gguf'),
          _lfs('Model-Q4_K_M.gguf', 400),
        ]),
      ),
    );

    final resolved = await resolve() as RepoResolved;

    expect(resolved.quants.map((quant) => quant.label), ['Q4_K_M']);
  });

  test('leaves the architecture to the header when the Hub has none', () async {
    hubAnswers(
      HfRepoResolved(
        _model([_lfs('Model-Q4_K_M.gguf', 400)], architecture: null),
      ),
    );

    final resolved = await resolve() as RepoResolved;

    expect(resolved.architecture, isNull);
    expect(resolved.profile, isNull);
    expect(resolved.contextLength, isNull);
    expect(resolved.quants, hasLength(1));
  });

  test('runs repos the Hub files under a text-writing task', () async {
    for (final task in ['text-generation', 'image-text-to-text']) {
      hubAnswers(
        HfRepoResolved(
          _model([_lfs('Model-Q4_K_M.gguf', 400)], pipelineTag: task),
        ),
      );

      expect(await resolve(), isA<RepoResolved>(), reason: task);
    }
  });

  group('offers incompatible models for download', () {
    Future<RepoResolved> resolvedFor(HfModel model) async {
      hubAnswers(HfRepoResolved(model));
      return await resolve() as RepoResolved;
    }

    test('reports a non-chat task without withholding its quants', () async {
      final resolved = await resolvedFor(
        _model(
          [_lfs('Model-Q4_K_M.gguf', 400)],
          pipelineTag: 'sentence-similarity',
        ),
      );

      expect(
        resolved.unrunnable,
        isA<NotAChatModel>().having(
          (reason) => reason.task,
          'task',
          'sentence-similarity',
        ),
      );
      expect(resolved.quants.single.label, 'Q4_K_M');
    });

    test('reports an untagged repo named for embeddings', () async {
      final resolved = await resolvedFor(
        _model(
          [_lfs('Qwen3-Embedding-0.6B-Q8_0.gguf', 400)],
          id: 'Qwen/Qwen3-Embedding-0.6B-GGUF',
        ),
      );

      expect(
        resolved.unrunnable,
        isA<NotAChatModel>().having(
          (reason) => reason.task,
          'task',
          'feature-extraction',
        ),
      );
      expect(resolved.quants.single.label, 'Q8_0');
    });

    test('reports an architecture no profile runs', () async {
      final resolved = await resolvedFor(
        _model([_lfs('Model-Q4_K_M.gguf', 400)], architecture: 'llama'),
      );

      expect(
        resolved.unrunnable,
        isA<ArchitectureUnsupported>().having(
          (reason) => reason.architecture,
          'architecture',
          'llama',
        ),
      );
      expect(resolved.profile, isNull);
      expect(resolved.quants.single.files, hasLength(1));
    });

    test('reports a template from another family', () async {
      final resolved = await resolvedFor(
        _model(
          [_lfs('Model-Q4_K_M.gguf', 400)],
          architecture: 'qwen2',
          chatTemplate: deepSeekTemplate,
        ),
      );

      expect(
        resolved.unrunnable,
        isA<TemplateUnrecognized>().having(
          (reason) => reason.architecture,
          'architecture',
          'qwen2',
        ),
      );
      expect(resolved.quants.single.label, 'Q4_K_M');
    });

    test('keeps quants it does not know', () async {
      final resolved = await resolvedFor(
        _model([
          _lfs('Model-NVFP4.gguf', 400),
          _lfs('Model-NVFP4-copy.gguf', 400),
          _lfs('model.gguf', 400),
        ]),
      );

      expect(resolved.quants.map((quant) => quant.label), [
        'NVFP4',
        'NVFP4',
        'model.gguf',
      ]);
      expect(resolved.quants.map((quant) => quant.type), [null, null, null]);
      expect(resolved.quants.map((quant) => quant.sizeBytes), [400, 400, 400]);
    });
  });

  group('reports nothing to download', () {
    Future<UnrunnableReason> reasonFor(HfModel model) async {
      hubAnswers(HfRepoResolved(model));
      return (await resolve() as RepoNoQuants).reason;
    }

    test('when there are no GGUF files', () async {
      final reason = await reasonFor(
        const HfModel(id: 'org/Model-GGUF'),
      );

      expect(reason, isA<NoGgufFiles>());
    });

    test('when no quant is complete and sized', () async {
      final reason = await reasonFor(
        _model([
          const SiblingInfo(relativeFilename: 'Model-Q4_K_M.gguf'),
        ]),
      );

      expect((reason as NoSupportedQuants).labels, ['Q4_K_M']);
    });
  });

  test('names the repo as the Hub spells it', () async {
    hubAnswers(
      HfRepoResolved(
        _model([_lfs('Model-Q4_K_M.gguf', 400)], id: 'Org/Model-GGUF'),
      ),
    );

    final resolved = await resolver.resolve('org/model-gguf') as RepoResolved;

    expect(resolved.repo, 'Org/Model-GGUF');
    final quant = resolved.quants.single;
    expect(quant.repo, 'Org/Model-GGUF');
    expect(quant.downloadId, 'Org/Model-GGUF:Model-Q4_K_M.gguf');
    expect(quant.files.single.url.path, startsWith('/Org/Model-GGUF/'));
  });

  test('finds nothing for a malformed repo id', () async {
    final resolution = await resolver.resolve('not a repo');

    expect(resolution, isA<RepoNotFound>());
    expect(resolution.repo, 'not a repo');
    verifyNever(() => hub.getModel(any()));
  });

  test('finds nothing when the Hub does not know the repo', () async {
    hubAnswers(HfRepoNotFound(RepoId.tryParse('org/Model-GGUF')!));

    expect(await resolve(), isA<RepoNotFound>());
  });

  test('says why the Hub could not be asked', () async {
    hubAnswers(const HfRequestFailed(message: 'offline'));

    final failed = await resolve() as RepoLookupFailed;

    expect(failed.message, 'offline');
    expect(failed.repo, 'org/Model-GGUF');
  });
}
