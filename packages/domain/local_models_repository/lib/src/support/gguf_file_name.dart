import 'package:intentions/intentions.dart';
import 'package:path/path.dart' as p;

/// What a GGUF's file name says: whether it is a model at all, which split
/// file it is, and its quant.
@model
final class GgufFileName {
  GgufFileName(this.path, {required p.Context paths})
    : _paths = paths,
      baseName = paths.basename(path),
      _shard = _shardPattern.firstMatch(paths.basename(path));

  /// `model-Q4_K_M-00001-of-00003.gguf` and
  /// `model-Q4_K_M.gguf-00001-of-00003.gguf`.
  static final _shardPattern = RegExp(
    r'^(.+?)([-.])(\d{5})-of-(\d{5})\.gguf$',
    caseSensitive: false,
  );

  static final _extension = RegExp(r'\.gguf$', caseSensitive: false);

  /// Standard quant tokens (`Q4_K_M`, `IQ2_XXS`, `TQ1_0`, `Q8_0`), float types
  /// (`F16`, `BF16`) and microscaling formats (`MXFP4`, `NVFP4`).
  static final _quantPattern = RegExp(
    r'(?:^|[._-])((?:[IT]?Q\d+_(?:K_[A-Z]+|[A-Z0-9]+)|B?FP?\d+'
    r'|INT\d+|(?:MX|NV)FP\d+))'
    r'(?:[._-]|$)',
    caseSensitive: false,
  );

  final String path;

  final String baseName;

  final p.Context _paths;

  final RegExpMatch? _shard;

  /// The name without its extension or split suffix.
  String get stem =>
      (_shard?.group(1) ?? baseName).replaceFirst(_extension, '');

  /// One-based.
  int get shardIndex => int.parse(_shard?.group(3) ?? '1');

  int get shardCount => int.parse(_shard?.group(4) ?? '1');

  static final _auxiliaryWeights = RegExp(
    '^(?:dflash|mtp)[-_.]',
    caseSensitive: false,
  );

  static final _engram = RegExp(
    r'^(.+)-engram-[a-z0-9_]+\.gguf$',
    caseSensitive: false,
  );

  /// Only a named companion of a two-part backbone can fill a missing slot.
  String? get engramFamily {
    if (!isFirstShard || shardCount != 2 || quantLabel == null) return null;
    final suffix = RegExp(
      '-(?:UD-)?${quantLabel!}'
      r'$',
      caseSensitive: false,
    );
    final match = suffix.firstMatch(stem);
    return match == null ? null : _family(stem.substring(0, match.start));
  }

  String? get tableFamily {
    final match = _engram.firstMatch(baseName);
    return match == null ? null : _family(match.group(1)!);
  }

  String _family(String prefix) =>
      _paths.join(_paths.dirname(path), prefix.toLowerCase());

  bool get isProjector =>
      _extension.hasMatch(baseName) &&
      baseName.toLowerCase().contains('mmproj');

  /// Excludes vision projectors, embedding tables and draft weights.
  bool get isModel =>
      !isProjector &&
      _extension.hasMatch(baseName) &&
      tableFamily == null &&
      !_auxiliaryWeights.hasMatch(baseName);

  bool get isFirstShard => shardIndex == 1;

  /// Uppercase, e.g. `Q4_K_M`, or null when the name carries none.
  String? get quantLabel => _quantPattern
      .firstMatch(stem)
      ?.group(1)
      ?.toUpperCase()
      .replaceFirst(RegExp('^FP'), 'F');

  /// Every file of the model this one belongs to, first to last.
  List<String> get shardPaths => switch (_shard) {
    null => [path],
    final shard => [
      for (var index = 1; index <= shardCount; index++)
        _paths.normalize(
          _paths.join(
            _paths.dirname(path),
            '${shard.group(1)}${shard.group(2)}${_pad(index)}-of-'
            '${shard.group(4)}.gguf',
          ),
        ),
    ],
  };

  static String _pad(int index) => '$index'.padLeft(5, '0');
}
