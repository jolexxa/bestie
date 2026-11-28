import 'package:file/file.dart';
import 'package:intentions/intentions.dart';
import 'package:json_file/json_file.dart';
import 'package:sandbox_grant_store/src/sandbox_grants.dart';

/// Reads and writes the single sandbox-grants document.
@dataSource
class SandboxGrantStore {
  SandboxGrantStore({required this.file, required this.fileSystem});

  final String file;
  final FileSystem fileSystem;

  SandboxGrants load() {
    final read = readJsonFileSync(
      fileSystem,
      file,
      SandboxGrantsMapper.fromJson,
    );
    return switch (read) {
      StoreLoaded(:final value) => value,
      _ => const SandboxGrants(),
    };
  }

  /// Deletes the document.
  void clear() {
    final handle = fileSystem.file(file);
    if (handle.existsSync()) handle.deleteSync();
  }

  void save(SandboxGrants grants) =>
      writeJsonFileSync(fileSystem, file, grants.toMap());
}
