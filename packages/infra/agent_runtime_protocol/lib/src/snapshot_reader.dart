import 'package:prompt_content_protocol/prompt_content_protocol.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// Access to the snapshots belonging to one conversation.
abstract interface class SnapshotReader {
  Future<ReadImageResult> read(ImageRef reference);
}

sealed class ReadImageResult {
  const ReadImageResult();
}

final class ImageRead extends ReadImageResult {
  const ImageRead(this.image);
  final PromptImage image;
}

final class ImageUnavailable extends ReadImageResult {
  const ImageUnavailable();
}
