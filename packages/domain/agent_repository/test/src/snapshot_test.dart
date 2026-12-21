import 'dart:typed_data';

import 'package:agent_repository/agent_repository.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:file/file.dart';
import 'package:file/memory.dart';
import 'package:prompt_content_protocol/prompt_content_protocol.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

void main() {
  late MemoryFileSystem fs;
  late ConversationLayout layout;
  late ConversationStore store;
  final red = PromptImage(Uint8List.fromList([255, 216, 255, 1]));
  final blue = PromptImage(Uint8List.fromList([255, 216, 255, 2]));
  setUp(() {
    fs = MemoryFileSystem.test();
    layout = ConversationLayout(conversationsDir: '/history', path: fs.path);
    store = ConversationStore(layout: layout, fileSystem: fs);
  });

  test(
    'restores the original snapshot after concurrent saves and a source edit',
    () async {
      final source = fs.file('/source')..writeAsBytesSync(red.bytes);
      final results = await Future.wait([
        store.saveImage('1', PromptImage(source.readAsBytesSync())),
        store.saveImage('1', red),
      ]);
      expect(results, everyElement(isA<ImageSaved>()));
      final ref = (results.first as ImageSaved).reference;
      expect((results.last as ImageSaved).reference, ref);
      expect(fs.directory(layout.imagesDir('1')).listSync(), hasLength(1));
      final time = DateTime.utc(2026);
      await store.save(
        AgentSessionData(
          conversationId: '1',
          agentId: 'primary',
          workingDirectory: '/',
          createdAt: time,
          updatedAt: time,
          entries: [
            MessageEntry(
              id: 'msg',
              timestamp: time,
              responseId: 1,
              entry: TranscriptEntry(
                id: TranscriptEntryId.v7(),
                role: Role.tool,
                blocks: [
                  TranscriptToolCallResponseBlock(
                    id: TranscriptBlockId.v7(),
                    response: ToolCallSucceeded.withImages(
                      callId: 'call',
                      toolName: 'view_image',
                      content: 'read',
                      images: [ref],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
      source.writeAsBytesSync(blue.bytes);
      final reopened = ConversationStore(layout: layout, fileSystem: fs);
      final data = await reopened.load('1', agentId: 'primary');
      final entry = (data!.entries.single as MessageEntry).entry;
      final reply =
          entry.toolResponseBlocks.single.response as ToolCallSucceeded;
      final result = await reopened.readImage('1', reply.images.single);
      expect((result as ImageRead).image.bytes, red.bytes);
      final newer = await reopened.saveImage(
        '1',
        PromptImage(source.readAsBytesSync()),
      );
      expect((newer as ImageSaved).reference, isNot(ref));
      expect(await store.readImage('2', ref), isA<ImageUnavailable>());
      await store.saveImage('2', red);
      await store.deleteOthers(keep: '1');
      expect(await store.readImage('1', ref), isA<ImageRead>());
      expect(await store.readImage('2', ref), isA<ImageUnavailable>());
      await store.delete('1');
      expect(await store.readImage('1', ref), isA<ImageUnavailable>());
    },
  );

  test(
    'validates scope, digest, media type and length on every read',
    () async {
      final ref = (await store.saveImage('1', red) as ImageSaved).reference;
      expect(await store.saveImage('../outside', red), isA<ImageSaveFailed>());
      expect(
        await store.saveImage('1', PromptImage(Uint8List(1))),
        isA<ImageSaveFailed>(),
      );
      for (final invalid in [
        ref.copyWith(digest: '../outside'),
        ref.copyWith(mediaType: 'image/png'),
        ref.copyWith(byteCount: 0),
        ref.copyWith(byteCount: 3),
        ref.copyWith(byteCount: 5),
      ]) {
        expect(await store.readImage('1', invalid), isA<ImageUnavailable>());
      }
      final file = fs.directory(layout.imagesDir('1')).childFile(ref.digest)
        ..writeAsBytesSync(blue.bytes);
      expect(await store.readImage('1', ref), isA<ImageUnavailable>());
      expect(await store.saveImage('1', red), isA<ImageSaved>());
      file.deleteSync();
      expect(await store.readImage('1', ref), isA<ImageUnavailable>());
      fs.file('/external').writeAsBytesSync(red.bytes);
      fs.link(file.path).createSync('/external');
      expect(await store.readImage('1', ref), isA<ImageUnavailable>());
      expect(await store.saveImage('1', red), isA<ImageSaveFailed>());
      fs
          .link(layout.imagesDir('2'))
          .createSync(layout.imagesDir('1'), recursive: true);
      expect(await store.saveImage('2', blue), isA<ImageSaveFailed>());
    },
  );

  test('read and cleanup failures return typed outcomes', () async {
    var restricted = false;
    final locked = MemoryFileSystem.test(
      opHandle: (path, op) {
        if (restricted &&
            [
              FileSystemOp.open,
              FileSystemOp.write,
              FileSystemOp.delete,
            ].contains(op)) {
          throw const FileSystemException('blocked');
        }
      },
    );
    final history = ConversationStore(layout: layout, fileSystem: locked);
    final saved = await history.saveImage('1', red) as ImageSaved;
    restricted = true;
    expect(
      await history.readImage('1', saved.reference),
      isA<ImageUnavailable>(),
    );
    expect(await history.saveImage('1', blue), isA<ImageSaveFailed>());
  });

  test('failed publication cleans up its own temporary file', () async {
    final broken = MemoryFileSystem.test(
      opHandle: (path, op) {
        if (op == FileSystemOp.write) {
          throw const FileSystemException('broken');
        }
      },
    );
    final history = ConversationStore(layout: layout, fileSystem: broken);
    expect(await history.saveImage('1', red), isA<ImageSaveFailed>());
    expect(broken.directory(layout.imagesDir('1')).listSync(), isEmpty);
  });
}
