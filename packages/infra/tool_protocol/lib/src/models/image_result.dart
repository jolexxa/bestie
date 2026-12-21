import 'package:tool_protocol/src/models/tool_call_response.dart';

sealed class AcceptImageResult {
  const AcceptImageResult();
}

final class ImageRequestExpired extends AcceptImageResult {
  const ImageRequestExpired();
}

sealed class SaveImageResult extends AcceptImageResult {
  const SaveImageResult();
}

final class ImageSaved extends SaveImageResult {
  const ImageSaved(this.reference);
  final ImageRef reference;
}

final class ImageSaveFailed extends SaveImageResult {
  const ImageSaveFailed(this.message);
  final String message;
}
