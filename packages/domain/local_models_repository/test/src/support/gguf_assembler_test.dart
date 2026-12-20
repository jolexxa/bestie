import 'package:local_models_repository/src/models/gguf_assembly.dart';
import 'package:local_models_repository/src/support/gguf_assembler.dart';
import 'package:local_models_repository/src/support/gguf_file_name.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  List<GgufAssembly> assemble(List<String> names) => GgufAssembler(
    names.map((name) => GgufFileName(name, paths: p.url)),
  ).assemblies.toList();

  const first = 'dir/model-Q4_K_M-00001-of-00002.gguf';
  const second = 'dir/model-Q4_K_M-00002-of-00002.gguf';
  const table = 'dir/model-engram-IQ4_NL.gguf';

  test('distinguishes standalone files and numbered shards', () {
    final models = assemble([second, 'model.gguf', first, table]);
    expect(models.whereType<SingleGguf>().single.sources, ['model.gguf']);
    final sharded = models.whereType<ShardedGguf>().single;
    expect(sharded.sources, [first, second]);
    expect(sharded.outputs, isEmpty);
  });

  test(
    'does not count duplicates, another directory or wrong shard numbers',
    () {
      expect(
        assemble([
          first,
          first,
          'dir/model-Q4_K_M-00003-of-00002.gguf',
          'other/model-Q4_K_M-00002-of-00002.gguf',
        ]),
        isEmpty,
      );
      expect(
        assemble([first, 'dir/model-Q4_K_M-00002-of-00003.gguf']),
        isEmpty,
      );
    },
  );

  test('a matching auxiliary table produces one new shard', () {
    final model = assemble([table, first]).single as GgufWithEngram;
    expect(model.sources, [first, table]);
    expect(model.outputs, [second]);
    expect(model.companions, [table]);
  });
}
