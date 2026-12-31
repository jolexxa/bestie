import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:agent_repository/src/conversation/clear_conversations_result.dart';
import 'package:agent_repository/src/conversation/conversation_id.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart'
    show ImageRead, ImageUnavailable, ReadImageResult;
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:crypto/crypto.dart';
import 'package:file/file.dart';
import 'package:intentions/intentions.dart';
import 'package:prompt_content_protocol/prompt_content_protocol.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:uuid/uuid.dart';

/// Persists conversations as a directory per conversation holding a directory
/// per agent. Sole owner of everything under the layout's directory.
@dataSource
class ConversationStore {
  ConversationStore({required this.layout, required this.fileSystem});

  final ConversationLayout layout;
  final FileSystem fileSystem;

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
      final temp = folder.childFile('.${const Uuid().v4()}.tmp');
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
    if (!ConversationId.isValid(id)) return null;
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

  /// Writes [session], replacing what is there. The bytes land in a temporary
  /// file that is renamed over the real one, so a reader never sees a
  /// half-written session and a write that dies partway leaves the previous
  /// one intact.
  Future<void> save(AgentSessionData session) async {
    await fileSystem
        .directory(layout.agentDir(session.conversationId, session.agentId))
        .create(recursive: true);
    final path = _sessionFile(session.conversationId, session.agentId);
    final pending = fileSystem.file('$path$_pendingSuffix');
    await pending.writeAsString(jsonEncode(session.toMap()));
    await pending.rename(path);
  }

  Future<AgentSessionData?> load(
    String conversationId, {
    required String agentId,
  }) async {
    final file = fileSystem.file(_sessionFile(conversationId, agentId));
    if (!file.existsSync()) return null;
    final contents = await file.readAsString();
    final json = jsonDecode(contents) as Map<String, Object?>;
    return AgentSessionDataMapper.fromMap(json);
  }

  /// Every conversation with a readable primary session, in no particular
  /// order. Directories whose primary session is missing or unreadable are
  /// left out rather than failing the whole listing.
  Future<List<ConversationSummary>> summaries() async {
    final dir = fileSystem.directory(layout.conversationsDir);
    if (!dir.existsSync()) return const [];

    final summaries = <ConversationSummary>[];
    await for (final entity in dir.list()) {
      if (entity is! Directory) continue;
      final data = await _loadQuietly(entity.basename);
      if (data == null) continue;
      summaries.add(ConversationSummary.fromSessionData(data));
    }
    return summaries;
  }

  Future<AgentSessionData?> _loadQuietly(String conversationId) async {
    try {
      return await load(conversationId, agentId: primaryAgentSessionId);
    } on Object catch (_) {
      return null;
    }
  }

  /// Includes incomplete conversations and orphaned output, even when a
  /// session cannot be read. Never follow links outside the store.
  Future<ClearConversationsResult> deleteOthers({required String keep}) async {
    final root = layout.conversationsDir;
    try {
      final type = await fileSystem.type(root, followLinks: false);
      if (type == FileSystemEntityType.notFound) {
        return const ConversationsCleared();
      }
      if (type != FileSystemEntityType.directory || keep.isEmpty) {
        return const ClearConversationsFailed(
          'Invalid conversations directory or current conversation.',
        );
      }
      final entries = await fileSystem
          .directory(root)
          .list(followLinks: false)
          .toList();
      for (final entry in entries) {
        if (entry is! Directory || entry.basename == keep) continue;
        await entry.delete(recursive: true);
      }
      return const ConversationsCleared();
    } on FileSystemException catch (error) {
      return ClearConversationsFailed(error.message);
    }
  }

  /// Removes a conversation whole.
  Future<void> delete(String conversationId) async {
    final dir = fileSystem.directory(layout.conversationDir(conversationId));
    if (dir.existsSync()) await dir.delete(recursive: true);
  }

  /// Extension of the half-written file a [save] renames into place.
  static const _pendingSuffix = '.tmp';
  static const _sessionFileName = 'session.json';

  String _sessionFile(String conversationId, String agentId) => fileSystem.path
      .join(layout.agentDir(conversationId, agentId), _sessionFileName);
}
