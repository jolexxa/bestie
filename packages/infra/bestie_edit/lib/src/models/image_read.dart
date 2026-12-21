import 'dart:typed_data';

sealed class ImageReadResult {
  const ImageReadResult();
}

final class ImageBytes extends ImageReadResult {
  const ImageBytes(this.bytes);
  final Uint8List bytes;
}

final class ImageReadFailed extends ImageReadResult {
  const ImageReadFailed(this.reason);
  final ImageReadFailure reason;
}

enum ImageReadFailure { missing, denied, nonRegular, tooLarge, io, cancelled }
