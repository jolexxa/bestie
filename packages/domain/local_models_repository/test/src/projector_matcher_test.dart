import 'package:local_models_repository/local_models_repository.dart';
import 'package:local_models_repository/src/projector_matcher.dart';
import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:test/test.dart';

import 'support/fixtures.dart';

void main() {
  const matcher = ProjectorMatcher();
  const automatic = AutomaticProjector();
  const source = DownloadedSource(
    downloadId: 'org/Q:model',
    repo: 'org/Q',
    file: 'Q4_K_M/model.gguf',
    revision: 'abc',
  );
  final model = supportedModel(source: source, checkpoint: 'Qwen4 35B A3B');
  LocalProjector projector(
    String quant, {
    String repo = 'org/Q',
    String folder = '',
    String revision = 'abc',
    String name = 'Qwen4-35B-A3B',
    bool audioOnly = false,
    int? width,
    String? type,
  }) => LocalProjector(
    id: quant,
    file: IndexedFile(path: '/models/$quant', size: 123, modifiedMicros: 0),
    displayName: name,
    fingerprint: 'abc',
    source: DownloadedSource(
      downloadId: '$repo:$quant',
      repo: repo,
      file: '${folder}mmproj-$quant.gguf',
      revision: revision,
    ),
    capabilities: ProjectorCapabilities(
      hasVisionEncoder: !audioOnly,
      visionArchitecture: type,
      outputWidth: width,
      hasAudioEncoder: true,
    ),
    quantization: quant,
    checkpoint: name,
  );
  final q8 = projector('Q8_0');
  final f16 = projector('F16');
  test('unknown architectures and unrelated checkpoints require review', () {
    final unknown = supportedModel(
      architecture: const AnyArchitecture('future'),
    );
    expect(matcher.evaluate(unknown, q8), isA<UnverifiedProjector>());
  });
  test('honors the variant chosen at download and records its users', () {
    final chosen = model.withSource(
      const DownloadedSource(
        downloadId: 'org/Q:model',
        repo: 'org/Q',
        file: 'model.gguf',
        revision: 'abc',
        companionId: 'org/Q:F16',
      ),
    );
    final result = matcher.resolve(chosen, automatic, [q8, f16]);
    final library = ModelLibrary(
      models: [chosen],
      pairings: {chosen.id: result},
    );
    expect(
      library.projectorOf(chosen.id)?.match(f16.id),
      isA<BundledProjector>(),
    );
    expect(library.usingProjector(f16.id), [chosen]);
    expect(library.usingProjector(q8.id), isEmpty);
  });

  test('an exact companion survives a renamed model in the same revision', () {
    final renamed = supportedModel(
      checkpoint: 'Src Bf16 Uncensored',
      source: const DownloadedSource(
        downloadId: 'org/Q:model',
        repo: 'org/Q',
        file: 'model.gguf',
        revision: 'abc',
        companionId: 'org/Q:F16',
      ),
    );
    expect(matcher.resolve(renamed, automatic, [q8, f16]).active, f16);
    for (final unrelated in [
      q8,
      projector('F16', revision: 'different'),
      projector('F16', folder: 'elsewhere/'),
      projector('F16', audioOnly: true),
    ]) {
      expect(matcher.resolve(renamed, automatic, [unrelated]).active, isNull);
    }
  });

  test('rejects known width and vision architecture mismatches', () {
    final qwen = supportedModel(
      architecture: ModelArchitecture.parse('qwen4exp'),
      embeddingWidth: 2048,
    );
    expect(
      matcher.evaluate(qwen, projector('F16', width: 4096)),
      isA<IncompatibleProjector>(),
    );
    expect(
      matcher.evaluate(qwen, projector('F16', type: 'pixtral')),
      isA<IncompatibleProjector>(),
    );
  });

  test('prefers bundled Q8 and respects explicit choices', () {
    expect(matcher.resolve(model, automatic, [f16, q8]).active, q8);
    final nested = projector('F16', folder: 'Q4_K_M/');
    expect(matcher.resolve(model, automatic, [nested, q8]).active, nested);
    expect(
      matcher.resolve(model, const DisabledProjector(), [q8]).active,
      isNull,
    );
    const selected = SelectedProjector('F16');
    expect(matcher.resolve(model, selected, [q8, f16]).active, f16);
    expect(matcher.resolve(model, selected, [q8]).active, isNull);
  });
  test('pairs a unique cross-repo checkpoint and avoids ambiguous guesses', () {
    final stale = projector('Q8_0', revision: 'stale');
    expect(matcher.resolve(model, automatic, [stale]).active, isNull);
    final other = projector('F16', repo: 'other/model');
    expect(matcher.resolve(model, automatic, [other]).active, other);
    expect(
      matcher.resolve(model, automatic, [
        other,
        projector('BF16', repo: 'org/B'),
      ]).active,
      isNull,
    );
    expect(
      matcher.evaluate(model, projector('F16', folder: 'unrelated/')),
      isA<UnverifiedProjector>(),
    );
  });
  test('permits uncertain overrides and refuses audio-only projectors', () {
    final different = projector('F16', name: 'Another');
    final audio = projector('F16', audioOnly: true);
    const explicit = SelectedProjector('F16');
    expect(
      matcher.resolve(model, automatic, [different, audio]).active,
      isNull,
    );
    expect(matcher.resolve(model, explicit, [audio]).active, isNull);
    expect(matcher.resolve(model, explicit, [different]).active, different);
  });
}
