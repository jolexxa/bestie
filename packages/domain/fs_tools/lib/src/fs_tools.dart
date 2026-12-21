import 'package:bestie_edit/bestie_edit.dart';
import 'package:edit_data_source/edit_data_source.dart';
import 'package:files_data_source/files_data_source.dart';
import 'package:fs_tools/src/create_file_outcome.dart';
import 'package:fs_tools/src/edit_file_outcome.dart';
import 'package:intentions/intentions.dart';
import 'package:process_host/process_host.dart';
import 'package:prompt_content_protocol/prompt_content_protocol.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// The filesystem tools a model may call: making a file and editing one in
/// place. Reading, listing and searching are shell commands. What each call
/// changes is filed for the user: the new file whole, the edit as a diff.
@repository
class FsTools {
  const FsTools({
    required EditDataSource editor,
    required FilesDataSource files,
  }) : _editor = editor,
       _files = files;

  final EditDataSource _editor;
  final FilesDataSource _files;

  Future<JobOutcome> readImage(
    String path, {
    required Future<void> cancelled,
    void Function(int, int)? onProgress,
    Sandbox? sandbox,
  }) async {
    final result = await _editor.readImage(
      path,
      limit: PromptImageBudget.maxBytes,
      cancelled: cancelled,
      onProgress: onProgress,
      sandbox: sandbox,
    );
    return switch (result) {
      ImageBytes(:final bytes) => switch (PromptImageFormat.detect(bytes)) {
        null => const JobFailed('Expected a PNG or JPEG file.'),
        final format => ImageJobSucceeded(
          'Image from $path (${format.mediaType}, ${bytes.length} bytes)',
          PromptImage(bytes),
        ),
      },
      ImageReadFailed(:final reason) => switch (reason) {
        ImageReadFailure.missing => const JobFailed('Image file not found.'),
        ImageReadFailure.denied => const JobFailed(
          'Permission denied reading the image.',
        ),
        ImageReadFailure.nonRegular => const JobFailed(
          'Expected a regular file.',
        ),
        ImageReadFailure.tooLarge => const JobFailed('Image exceeds 16 MiB.'),
        ImageReadFailure.io => const JobFailed('Could not read the image.'),
        ImageReadFailure.cancelled => const JobCanceled(
          'Image read cancelled.',
        ),
      },
    };
  }

  /// Replaces [oldText] with [newText] in the file at [path]. [oldText] must
  /// occur exactly once unless [replaceAll]. The edit runs under [sandbox]
  /// when one is given, and the diff it made is filed at [storeAt].
  Future<EditFileOutcome> editFile({
    required String path,
    required String oldText,
    required String newText,
    required String storeAt,
    bool replaceAll = false,
    Sandbox? sandbox,
  }) async {
    final run = await _editor.edit(
      ReplaceRequest(
        path: path,
        oldText: oldText,
        newText: newText,
        replaceAll: replaceAll,
      ),
      sandbox: sandbox,
    );
    return switch (run) {
      EditAnswered(:final reply) => _editOutcomeOf(path, reply, storeAt),
      EditNotAnswered() => EditFileEditorFailed(
        path,
        reason: _failureReason(run),
      ),
    };
  }

  /// Makes a new file at [path] holding [contents], parents included. The
  /// write runs under [sandbox] when one is given, and a copy of [contents]
  /// is filed at [storeAt].
  Future<CreateFileOutcome> createFile({
    required String path,
    required String contents,
    required String storeAt,
    Sandbox? sandbox,
  }) async {
    final run = await _editor.edit(
      CreateRequest(path: path, contents: contents),
      sandbox: sandbox,
    );
    return switch (run) {
      EditAnswered(:final reply) => _createOutcomeOf(
        path,
        reply,
        contents,
        storeAt,
      ),
      EditNotAnswered() => CreateFileEditorFailed(
        path,
        reason: _failureReason(run),
      ),
    };
  }

  Future<EditFileOutcome> _editOutcomeOf(
    String path,
    EditReply reply,
    String storeAt,
  ) async => switch (reply) {
    EditSucceeded(:final replacements, :final snippet, :final diff) =>
      EditFileSucceeded(
        path,
        replacements: replacements,
        snippet: snippet,
        diff: diff,
        body: await _files.storeProse(storeAt, diff.unified(path)),
      ),
    EditTargetMissing() => EditFileTargetMissing(path),
    EditAmbiguous(:final occurrences) => EditFileAmbiguous(
      path,
      occurrences: occurrences,
    ),
    EditNoChange() => EditFileNoChange(path),
    EditPathMissing() => EditFilePathMissing(path),
    EditIsDirectory() => EditFileIsDirectory(path),
    EditDenied() => EditFileDenied(path),
    EditNotText() => EditFileNotText(path),
    EditCreated() || EditPathExists() => EditFileEditorFailed(
      path,
      reason: _outOfTurn,
    ),
  };

  Future<CreateFileOutcome> _createOutcomeOf(
    String path,
    EditReply reply,
    String contents,
    String storeAt,
  ) async => switch (reply) {
    EditCreated() => CreateFileSucceeded(
      path,
      body: await _files.storeProse(storeAt, contents),
    ),
    EditPathExists() || EditIsDirectory() => CreateFilePathExists(path),
    EditDenied() => CreateFileDenied(path),
    EditSucceeded() ||
    EditTargetMissing() ||
    EditAmbiguous() ||
    EditNoChange() ||
    EditPathMissing() ||
    EditNotText() => CreateFileEditorFailed(path, reason: _outOfTurn),
  };

  /// Why a run that never produced a reply came to nothing.
  String _failureReason(EditNotAnswered run) => switch (run) {
    EditProgramNotStarted(:final failure) =>
      'the editor could not be started: ${failure.message}',
    EditProgramFailed(:final exit, :final stderr) =>
      stderr.isEmpty ? 'the editor ended with $exit' : stderr,
    EditProgramGarbled() => 'the editor answered with something unreadable',
  };

  static const _outOfTurn = 'the editor answered out of turn';
}
