import 'dart:isolate';
import 'dart:typed_data';

import 'package:agent_runtime_protocol/agent_runtime_protocol.dart'
    show ImageRead, ImageUnavailable, ReadImageResult, SnapshotReader;
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:conversation_store/src/session_path.dart';
import 'package:crypto/crypto.dart';
import 'package:file/file.dart';
import 'package:intentions/intentions.dart';
import 'package:prompt_content_protocol/prompt_content_protocol.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:uuid/uuid.dart';

/// Stages immutable image snapshots before their references are published.
@dataSource
class ConversationImages {
  ConversationImages({
    required this.layout,
    required this.fileSystem,
    Uuid ids = const Uuid(),
  }) : _ids = ids;

  final Uuid _ids;

  final ConversationLayout layout;
  final FileSystem fileSystem;

  SnapshotReader reader(String conversationId) =>
      _ConversationReader(this, conversationId);

  /// Snapshot names are content digests scoped to a single conversation.
  Future<SaveImageResult> saveImage(
    String conversationId,
    PromptImage image,
  ) async {
    final bytes = image.bytes;
    final format = PromptImageFormat.detect(bytes);
    if (format == null || bytes.length > PromptImageBudget.maxBytes) {
      return const ImageSaveFailed('Expected a PNG or JPEG up to 16 MiB.');
    }
    const failed = ImageSaveFailed('Could not save the conversation image.');
    File? pending;
    try {
      final folder = await _imageFolder(conversationId, create: true);
      if (folder == null) return failed;
      final reference = ImageRef(
        digest: await _digest(bytes),
        mediaType: format.mediaType,
        byteCount: bytes.length,
      );
      final target = folder.childFile(reference.digest);
      final type = await fileSystem.type(target.path, followLinks: false);
      if (type == FileSystemEntityType.file) {
        if (await readImage(conversationId, reference) is ImageRead) {
          return ImageSaved(reference);
        }
      } else if (type != FileSystemEntityType.notFound) {
        return failed;
      }
      final temp = folder.childFile('.${_ids.v4()}.tmp');
      await temp.create(exclusive: true);
      pending = temp;
      await temp.writeAsBytes(bytes, flush: true);
      await temp.rename(target.path);
      pending = null;
      return ImageSaved(reference);
    } on FileSystemException {
      return failed;
    } finally {
      if (pending != null) {
        try {
          await pending.delete();
        } on FileSystemException {
          // The conversation may already be gone.
        }
      }
    }
  }

  Future<ReadImageResult> readImage(
    String conversationId,
    ImageRef reference,
  ) async {
    const unavailable = ImageUnavailable();
    final count = reference.byteCount;
    if (count < 1 ||
        count > PromptImageBudget.maxBytes ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(reference.digest)) {
      return unavailable;
    }
    try {
      final folder = await _imageFolder(conversationId, create: false);
      if (folder == null) return unavailable;
      final file = folder.childFile(reference.digest);
      if (await fileSystem.type(file.path, followLinks: false) !=
          FileSystemEntityType.file) {
        return unavailable;
      }
      final builder = BytesBuilder(copy: false);
      await file.openRead(0, count + 1).forEach(builder.add);
      final bytes = builder.takeBytes();
      if (bytes.length != count ||
          PromptImageFormat.detect(bytes)?.mediaType != reference.mediaType ||
          await _digest(bytes) != reference.digest) {
        return unavailable;
      }
      return ImageRead(PromptImage(bytes));
    } on FileSystemException {
      return unavailable;
    }
  }

  Future<Directory?> _imageFolder(String id, {required bool create}) async {
    if (!validSessionId(id)) return null;
    for (final path in [
      layout.conversationsDir,
      layout.conversationDir(id),
      layout.imagesDir(id),
    ]) {
      var type = await fileSystem.type(path, followLinks: false);
      if (type == FileSystemEntityType.notFound && create) {
        await fileSystem.directory(path).create(recursive: true);
        type = await fileSystem.type(path, followLinks: false);
      }
      if (type != FileSystemEntityType.directory) return null;
    }
    return fileSystem.directory(layout.imagesDir(id));
  }

  static Future<String> _digest(Uint8List bytes) =>
      Isolate.run(() => sha256.convert(bytes).toString());
}

final class _ConversationReader implements SnapshotReader {
  const _ConversationReader(this._images, this._id);

  final ConversationImages _images;
  final String _id;

  @override
  Future<ReadImageResult> read(ImageRef reference) =>
      _images.readImage(_id, reference);
}
