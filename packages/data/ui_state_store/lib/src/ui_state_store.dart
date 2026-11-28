import 'package:file/file.dart';
import 'package:intentions/intentions.dart';
import 'package:json_file/json_file.dart';
import 'package:ui_state_store/src/ui_state.dart';

/// Reads and writes the single UI-state document. Every app instance writes
/// the same file, so a write lands whole or not at all, through a temp file
/// of this process's own.
@dataSource
class UiStateStore {
  UiStateStore({required this.file, required this.fileSystem});

  final String file;
  final FileSystem fileSystem;

  UiState load() =>
      switch (readJsonFileSync(fileSystem, file, UiStateMapper.fromJson)) {
        StoreLoaded(:final value) => value,
        // Nothing saved yet, or a document this version cannot read: the
        // layout starts over, rather than guessing at one.
        _ => const UiState(),
      };

  void save(UiState state) =>
      writeJsonFileSync(fileSystem, file, state.toMap());
}
