import 'dart:convert';
import 'dart:io' show pid;

import 'package:dart_mappable/dart_mappable.dart';
import 'package:file/file.dart';
import 'package:intentions/intentions.dart';
import 'package:ui_state_store/src/ui_state.dart';

/// Reads and writes the single UI-state document. Every app instance writes
/// the same file, so a write lands whole or not at all, through a temp file
/// of this process's own.
@dataSource
class UiStateStore {
  UiStateStore({required this.file, required this.fileSystem});

  final String file;
  final FileSystem fileSystem;

  UiState load() {
    final handle = fileSystem.file(file);
    if (!handle.existsSync()) return const UiState();
    final content = handle.readAsStringSync().trim();
    if (content.isEmpty) return const UiState();
    try {
      final decoded = jsonDecode(content) as Map<String, Object?>;
      return UiStateMapper.fromMap(decoded);
    } on FormatException {
      return const UiState();
    } on MapperException {
      return const UiState();
    }
  }

  void save(UiState state) {
    final handle = fileSystem.file(file);
    final parent = handle.parent;
    if (!parent.existsSync()) parent.createSync(recursive: true);
    fileSystem.file('$file.$pid.tmp')
      ..writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(state.toMap()),
        flush: true,
      )
      ..renameSync(file);
  }
}
