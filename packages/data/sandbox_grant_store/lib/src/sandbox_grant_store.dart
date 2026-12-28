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

  StoreReadResult<SandboxGrants> read() => readJsonFileSync(
    fileSystem,
    file,
    SandboxGrantsMapper.fromJson,
  );

  StoreWriteResult save(SandboxGrants grants) =>
      writeJsonFileSync(fileSystem, file, grants.toMap());
}
