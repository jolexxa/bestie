import 'package:local_server_protocol/src/models/model_index.dart';

/// The result of making one library revision available to the local server.
sealed class IndexPublicationResult {
  const IndexPublicationResult();
}

final class IndexPublished extends IndexPublicationResult {
  const IndexPublished(this.index);
  final ModelIndex index;
}

final class IndexPublicationFailed extends IndexPublicationResult {
  const IndexPublicationFailed(this.reason);
  final String reason;
}
