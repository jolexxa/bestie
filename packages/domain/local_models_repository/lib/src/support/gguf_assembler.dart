import 'package:intentions/intentions.dart';
import 'package:local_models_repository/src/local_models_repository.dart';
import 'package:local_models_repository/src/models/gguf_assembly.dart';
import 'package:local_models_repository/src/support/gguf_file_name.dart';

/// Discovers complete models from one listing. A numbered set takes
/// precedence over optional tables, even when a table is unambiguous.
@PartOf(LocalModelsRepository)
final class GgufAssembler {
  GgufAssembler(Iterable<GgufFileName> files) {
    for (final file in files) {
      if (file.tableFamily case final family?) {
        (_tables[family] ??= []).add(file);
      } else if (file.isModel) {
        _models[file.path] = file;
      }
    }
  }

  final _models = <String, GgufFileName>{};
  final _tables = <String, List<GgufFileName>>{};

  bool get isEmpty => _models.isEmpty;

  List<String> get labels =>
      _models.values.map((file) => file.quantLabel).nonNulls.toSet().toList();

  Iterable<GgufAssembly> get assemblies sync* {
    final pending = <String, List<GgufFileName>>{};
    for (final first in _models.values.where((file) => file.isFirstShard)) {
      if (first.shardCount > _models.length && first.shardCount != 2) continue;
      final expected = first.shardPaths;
      if (expected.isNotEmpty && expected.every(_models.containsKey)) {
        yield GgufAssembly.fromSources([
          for (final path in expected) _models[path]!,
        ]);
      } else if (first.engramFamily case final family?) {
        (pending[family] ??= []).add(first);
      }
    }
    for (final MapEntry(key: family, value: candidates) in pending.entries) {
      final first = candidates.singleOrNull;
      final table = _tables[family]?.singleOrNull;
      if (first != null && table != null) {
        yield GgufAssembly.fromSources([first, table]);
      }
    }
  }
}
