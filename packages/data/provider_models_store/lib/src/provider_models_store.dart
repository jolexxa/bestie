import 'package:file/file.dart';
import 'package:file/local.dart';
import 'package:intentions/intentions.dart';
import 'package:json_file/json_file.dart';
import 'package:provider_models_store/src/provider_models_entry.dart';
import 'package:provider_models_store/src/store_remove_result.dart';

/// The cached model lists in [dir], one file per provider.
@dataSource
class ProviderModelsStore {
  ProviderModelsStore({
    required this.dir,
    FileSystem fileSystem = const LocalFileSystem(),
  }) : _fileSystem = fileSystem;

  /// The directory holding one cached list per provider.
  final String dir;

  final FileSystem _fileSystem;

  static String fileNameFor(String providerId) => '$providerId.json';

  String _pathOf(String providerId) => _fileSystem.path.join(
    dir,
    fileNameFor(providerId),
  );

  /// The provider's cached list, exactly as it was fetched.
  Future<StoreReadResult<ProviderModelsEntry>> read(String providerId) =>
      readJsonFile(
        _fileSystem,
        _pathOf(providerId),
        ProviderModelsEntryMapper.fromJson,
      );

  /// Replaces the provider's cached list.
  Future<StoreWriteResult> write(
    String providerId,
    ProviderModelsEntry entry,
  ) => writeJsonFile(_fileSystem, _pathOf(providerId), entry.toMap());

  /// Drops the provider's cached list; a missing file is as good as
  /// dropped.
  Future<StoreRemoveResult> remove(String providerId) async {
    final file = _fileSystem.file(_pathOf(providerId));
    try {
      if (file.existsSync()) await file.delete();
      return const StoreRemoved();
    } on FileSystemException catch (error) {
      return StoreRemoveFailed('${error.message}: ${file.path}');
    }
  }
}
