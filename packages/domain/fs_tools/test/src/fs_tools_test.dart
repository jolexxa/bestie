import 'dart:typed_data';

import 'package:bestie_edit/bestie_edit.dart';
import 'package:edit_data_source/edit_data_source.dart';
import 'package:files_data_source/files_data_source.dart';
import 'package:fs_tools/fs_tools.dart';
import 'package:mocktail/mocktail.dart';
import 'package:process_host/process_host.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

class _MockEditDataSource extends Mock implements EditDataSource {}

class _MockFilesDataSource extends Mock implements FilesDataSource {}

class _FakeSandbox implements Sandbox {}

const _diff = FileDiff(
  hunks: [
    DiffHunk(
      oldStart: 1,
      oldCount: 1,
      newStart: 1,
      newCount: 1,
      lines: [
        DiffLine(kind: DiffLineKind.removed, text: 'old'),
        DiffLine(kind: DiffLineKind.added, text: 'new'),
      ],
    ),
  ],
  added: 1,
  removed: 1,
);

/// What the files data source answers for a body it filed at [storedAt].
StoredBody _filed(String text, {String storedAt = '/store/call'}) => StoredBody(
  head: Excerpt.lines(text, extent: LinePlace.start.advanced(text)),
  totalChars: text.length,
  storedAt: storedAt,
);

const _notStarted = EditProgramNotStarted(
  SpawnFailure(function: 'posix_spawnp', message: 'not found'),
);

void main() {
  setUpAll(() {
    registerFallbackValue(
      const ReplaceRequest(path: '', oldText: '', newText: ''),
    );
    registerFallbackValue(_FakeSandbox());
  });

  late _MockEditDataSource editor;
  late _MockFilesDataSource files;
  late FsTools tools;

  setUp(() {
    editor = _MockEditDataSource();
    files = _MockFilesDataSource();
    tools = FsTools(editor: editor, files: files);
    when(() => files.storeProse(any(), any())).thenAnswer(
      (invocation) async => _filed(invocation.positionalArguments[1] as String),
    );
  });

  void whenEditorRuns(EditRun run) => when(
    () => editor.edit(any(), sandbox: any(named: 'sandbox')),
  ).thenAnswer((_) async => run);

  test('accepts only recognized images and propagates failures', () async {
    final cancelled = Future<void>.value();
    final sandbox = _FakeSandbox();
    Future<JobOutcome> read(ImageReadResult result) {
      when(
        () => editor.readImage(
          'a',
          limit: 16 * 1024 * 1024,
          cancelled: cancelled,
          sandbox: sandbox,
        ),
      ).thenAnswer((_) async => result);
      return tools.readImage('a', cancelled: cancelled, sandbox: sandbox);
    }

    expect(
      await read(ImageBytes(Uint8List.fromList([255, 216, 255]))),
      isA<ImageJobSucceeded>(),
    );
    expect(await read(ImageBytes(Uint8List(0))), isA<JobFailed>());
    for (final reason in ImageReadFailure.values) {
      expect(await read(ImageReadFailed(reason)), isA<JobFailed>());
    }
  });
  group('editFile', () {
    Future<EditFileOutcome> edit({bool replaceAll = false, Sandbox? sandbox}) =>
        tools.editFile(
          path: '/work/a.dart',
          oldText: 'old',
          newText: 'new',
          storeAt: '/store/call',
          replaceAll: replaceAll,
          sandbox: sandbox,
        );

    test('hands the request and sandbox down as they were given', () async {
      final sandbox = _FakeSandbox();
      whenEditorRuns(const EditAnswered(EditNoChange()));

      await edit(replaceAll: true, sandbox: sandbox);

      verify(
        () => editor.edit(
          const ReplaceRequest(
            path: '/work/a.dart',
            oldText: 'old',
            newText: 'new',
            replaceAll: true,
          ),
          sandbox: sandbox,
        ),
      ).called(1);
    });

    test('carries a success through with what the editor said', () async {
      whenEditorRuns(
        const EditAnswered(
          EditSucceeded(replacements: 2, snippet: '     1\tnew', diff: _diff),
        ),
      );

      final outcome = await edit() as EditFileSucceeded;

      expect(outcome.path, '/work/a.dart');
      expect(outcome.replacements, 2);
      expect(outcome.snippet, '     1\tnew');
      expect(outcome.diff, _diff);
      expect(outcome.body.storedAt, '/store/call');
    });

    test('files the diff as unified text where it was told to', () async {
      whenEditorRuns(
        const EditAnswered(
          EditSucceeded(replacements: 1, snippet: '', diff: _diff),
        ),
      );

      await edit();

      verify(
        () => files.storeProse(
          '/store/call',
          '--- a//work/a.dart\n+++ b//work/a.dart\n@@ -1,1 +1,1 @@\n-old\n+new',
        ),
      ).called(1);
    });

    test('files nothing when the edit did not happen', () async {
      whenEditorRuns(const EditAnswered(EditTargetMissing()));

      await edit();

      verifyNever(() => files.storeProse(any(), any()));
    });

    test('names the file on every refusal', () async {
      final refusals = <EditReply, Type>{
        const EditTargetMissing(): EditFileTargetMissing,
        const EditAmbiguous(occurrences: 3): EditFileAmbiguous,
        const EditNoChange(): EditFileNoChange,
        const EditPathMissing(): EditFilePathMissing,
        const EditIsDirectory(): EditFileIsDirectory,
        const EditDenied(): EditFileDenied,
        const EditNotText(): EditFileNotText,
      };
      for (final MapEntry(key: reply, value: expected) in refusals.entries) {
        whenEditorRuns(EditAnswered(reply));

        final outcome = await edit();

        expect(outcome.runtimeType, expected);
        expect(outcome.path, '/work/a.dart');
      }
    });

    test('counts the occurrences an ambiguous edit found', () async {
      whenEditorRuns(const EditAnswered(EditAmbiguous(occurrences: 3)));

      expect((await edit() as EditFileAmbiguous).occurrences, 3);
    });

    test('treats an answer meant for a create as an editor fault', () async {
      for (final reply in const [EditCreated(), EditPathExists()]) {
        whenEditorRuns(EditAnswered(reply));

        final outcome = await edit() as EditFileEditorFailed;

        expect(outcome.reason, contains('out of turn'));
      }
    });

    test('explains an editor that never started', () async {
      whenEditorRuns(_notStarted);

      final outcome = await edit() as EditFileEditorFailed;

      expect(outcome.reason, contains('not found'));
    });

    test('repeats what a failed editor said on stderr', () async {
      whenEditorRuns(
        const EditProgramFailed(exit: ProcessExited(2), stderr: 'disk full'),
      );

      expect((await edit() as EditFileEditorFailed).reason, 'disk full');
    });

    test('names the exit when a failed editor said nothing', () async {
      whenEditorRuns(
        const EditProgramFailed(exit: ProcessSignaled(9), stderr: ''),
      );

      expect(
        (await edit() as EditFileEditorFailed).reason,
        contains('ProcessSignaled(9)'),
      );
    });

    test('explains an unreadable answer', () async {
      whenEditorRuns(const EditProgramGarbled('???'));

      expect(
        (await edit() as EditFileEditorFailed).reason,
        contains('unreadable'),
      );
    });
  });

  group('createFile', () {
    Future<CreateFileOutcome> create({Sandbox? sandbox}) => tools.createFile(
      path: '/work/new.dart',
      contents: 'void main() {}\n',
      storeAt: '/store/call',
      sandbox: sandbox,
    );

    test('files a copy of the new file where it was told to', () async {
      whenEditorRuns(const EditAnswered(EditCreated()));

      final outcome = await create() as CreateFileSucceeded;

      verify(
        () => files.storeProse('/store/call', 'void main() {}\n'),
      ).called(1);
      expect(outcome.body.totalLines, 1);
      expect(outcome.body.totalChars, 15);
    });

    test('files nothing when the file was not made', () async {
      whenEditorRuns(const EditAnswered(EditPathExists()));

      await create();

      verifyNever(() => files.storeProse(any(), any()));
    });

    test('hands the request and sandbox down as they were given', () async {
      final sandbox = _FakeSandbox();
      whenEditorRuns(const EditAnswered(EditCreated()));

      await create(sandbox: sandbox);

      verify(
        () => editor.edit(
          const CreateRequest(
            path: '/work/new.dart',
            contents: 'void main() {}\n',
          ),
          sandbox: sandbox,
        ),
      ).called(1);
    });

    test('names the file on every answer', () async {
      final answers = <EditReply, Type>{
        const EditCreated(): CreateFileSucceeded,
        const EditPathExists(): CreateFilePathExists,
        const EditIsDirectory(): CreateFilePathExists,
        const EditDenied(): CreateFileDenied,
      };
      for (final MapEntry(key: reply, value: expected) in answers.entries) {
        whenEditorRuns(EditAnswered(reply));

        final outcome = await create();

        expect(outcome.runtimeType, expected);
        expect(outcome.path, '/work/new.dart');
      }
    });

    test('treats an answer meant for an edit as an editor fault', () async {
      const strays = [
        EditSucceeded(replacements: 1, snippet: '', diff: _diff),
        EditTargetMissing(),
        EditAmbiguous(occurrences: 2),
        EditNoChange(),
        EditPathMissing(),
        EditNotText(),
      ];
      for (final reply in strays) {
        whenEditorRuns(EditAnswered(reply));

        final outcome = await create() as CreateFileEditorFailed;

        expect(outcome.reason, contains('out of turn'), reason: '$reply');
      }
    });

    test('explains an editor that never answered', () async {
      whenEditorRuns(_notStarted);

      final outcome = await create() as CreateFileEditorFailed;

      expect(outcome.reason, contains('not found'));
    });
  });
}
