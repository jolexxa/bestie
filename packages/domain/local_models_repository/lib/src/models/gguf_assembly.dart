import 'package:intentions/intentions.dart';
import 'package:local_models_repository/src/support/gguf_file_name.dart';

/// Files in transfer order, plus any outputs produced during installation.
/// Paths may be repo-relative during discovery or absolute after planning.
@model
sealed class GgufAssembly {
  GgufAssembly._(this.first, Iterable<String> files)
    : sources = List.unmodifiable(files);

  factory GgufAssembly.fromSources(List<GgufFileName> files) {
    final first = files.first;
    if (files.length == 1) return SingleGguf._(first);
    if (files.length == 2 &&
        first.engramFamily != null &&
        first.engramFamily == files.last.tableFamily) {
      return GgufWithEngram._(first, files.last.path);
    }
    return ShardedGguf._(first, files.map((file) => file.path));
  }

  final GgufFileName first;
  final List<String> sources;
  bool get requiresChecksums => outputs.isNotEmpty;
  List<String> get outputs => const [];
  Iterable<String> get companions => const [];
}

@model
final class SingleGguf extends GgufAssembly {
  SingleGguf._(GgufFileName first) : super._(first, [first.path]);
}

@model
final class ShardedGguf extends GgufAssembly {
  ShardedGguf._(super.first, super.files) : super._();
}

@model
final class GgufWithEngram extends GgufAssembly {
  GgufWithEngram._(GgufFileName first, this.table)
    : destination = first.shardPaths.last,
      super._(first, [first.path, table]);

  final String table;
  final String destination;

  @override
  List<String> get outputs => [destination];

  @override
  Iterable<String> get companions => [table];
}
