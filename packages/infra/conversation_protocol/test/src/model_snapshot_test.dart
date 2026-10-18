import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:test/test.dart';

void main() {
  const ready = ModelSnapshot.remote(
    modelId: 'openai/gpt-4o-mini',
    displayName: 'GPT-4o mini',
    contextSize: 128000,
    provider: 'OpenRouter',
  );

  test('a remote snapshot is ready with no progress', () {
    expect(ready.phase, ModelCardPhase.ready);
    expect(ready.progress, isNull);
  });

  test('compares by value', () {
    const same = ModelSnapshot(
      modelId: 'openai/gpt-4o-mini',
      displayName: 'GPT-4o mini',
      contextSize: 128000,
      provider: 'OpenRouter',
      phase: ModelCardPhase.ready,
    );
    const loading = ModelSnapshot(
      modelId: 'openai/gpt-4o-mini',
      displayName: 'GPT-4o mini',
      contextSize: 128000,
      provider: 'OpenRouter',
      phase: ModelCardPhase.loading,
      progress: 0.45,
    );

    expect(ready, same);
    expect(ready.hashCode, same.hashCode);
    expect(ready, isNot(loading));
    expect(loading.toString(), contains('0.45'));
  });

  test('a legacy model change decodes with the local provider', () {
    final entry = ModelChangeEntryMapper.fromMap({
      'id': 'm1',
      'timestamp': '2025-01-01T00:00:00.000Z',
      'modelId': 'org/model',
      'displayName': 'Model',
      'backend': 'llama_cpp',
      'quantLabel': 'Q4_K_M',
      'contextSize': 4096,
      'totalBytes': 1000,
    });

    expect(entry.provider, ModelChangeEntry.legacyModelProvider);
    expect(entry.contextSize, 4096);
  });
}
