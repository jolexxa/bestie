import 'package:bestie_edit/bestie_edit.dart';
import 'package:intentions/intentions.dart';
import 'package:process_host/process_host.dart';

/// Edits files by running the `bestie_edit` program, so every write goes
/// through the same confinement as a shell command.
@dataSource
class EditDataSource {
  const EditDataSource({required EditProgram program}) : _program = program;

  final EditProgram _program;

  Future<ImageReadResult> readImage(
    String path, {
    required int limit,
    required Future<void> cancelled,
    void Function(int, int)? onProgress,
    Sandbox? sandbox,
  }) => _program.readImage(
    path,
    limit: limit,
    cancelled: cancelled,
    onProgress: onProgress,
    sandbox: sandbox,
  );

  /// Performs [request], confined by [sandbox] when one is given.
  Future<EditRun> edit(EditRequest request, {Sandbox? sandbox}) =>
      _program.run(request, sandbox: sandbox);
}
