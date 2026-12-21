export 'package:prompt_content_protocol/prompt_content_protocol.dart';

/// Turn-owned inputs borrowed only while materializing an embedding.
abstract interface class PreparedEmbeddings {
  void dispose();
}
