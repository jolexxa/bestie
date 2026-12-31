import 'dart:async';
import 'dart:isolate';

import 'package:cancellation/cancellation.dart';
import 'package:file/file.dart';
import 'package:file_verification/src/file_hasher.dart';

/// An isolate can ask for digests without owning the hashing service.
/// Only the client crosses the isolate boundary. The owner listens for
/// requests before starting work and closes the channel when it settles.
final class FileHashRequests {
  FileHashRequests({CancellationToken cancellation = CancellationToken.none})
    : _cancellation = cancellation {
    _port.cast<_Request>().listen(_receive);
  }

  final _port = ReceivePort('file hash requests');
  final _events = StreamController<FileHashRequest>();
  final CancellationToken _cancellation;

  FileHasher get client => _RequestingHasher(_port.sendPort);
  Stream<FileHashRequest> get events => _events.stream;

  void _receive(_Request request) {
    if (!_events.hasListener) {
      request.reply.send(const FileHashFailed());
      return;
    }
    _events.add(FileHashRequest._(request, _cancellation));
  }

  void close() {
    _port.close();
    unawaited(_events.close());
  }
}

/// Each request has a private reply port. A late reply can never satisfy
/// another file's request.
final class FileHashRequest {
  const FileHashRequest._(this._request, this.cancellation);

  final _Request _request;
  final CancellationToken cancellation;
  String get path => _request.path;

  void respond(FileHashResult result) => _request.reply.send(result);
}

final class _Request {
  const _Request(this.path, this.reply);

  final String path;
  final SendPort reply;
}

final class _RequestingHasher implements FileHasher {
  const _RequestingHasher(this._requests);

  final SendPort _requests;

  @override
  Future<FileHashResult> sha256Of(
    File file, {
    required CancellationToken cancellation,
  }) async {
    if (cancellation.isCancellationRequested) return const FileHashCancelled();
    final replies = ReceivePort('file hash result');
    try {
      _requests.send(_Request(file.absolute.path, replies.sendPort));
      final result = await replies.first as FileHashResult;
      return cancellation.isCancellationRequested
          ? const FileHashCancelled()
          : result;
    } finally {
      replies.close();
    }
  }
}
