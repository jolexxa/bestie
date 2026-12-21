import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:server_lifecycle/server_lifecycle.dart';

/// Wire bytes stay charged until the handler releases the request, including
/// the interval between engine submission and acknowledgement.
final class RequestBodies {
  RequestBodies({
    required this.limit,
    required this.capacity,
    this.deadline = const Duration(seconds: 30),
  });
  final int limit;
  final int capacity;
  final Duration deadline;
  int _held = 0;
  int _active = 0;

  Future<void> handle(
    HttpRequest request,
    Future<void> Function(String) accept,
  ) async {
    final length = request.contentLength;
    if (length > limit) return _tooLarge(request);
    if (_active >= 64 || length > capacity - _held) return _busy(request);
    final chunks = StreamIterator<List<int>>(request);
    var charged = length < 0 ? 0 : length;
    _active++;
    _held += charged;
    try {
      final result = await _read(chunks, (size) {
        if (size <= charged) return true;
        if (size - charged > capacity - _held) return false;
        _held += size - charged;
        charged = size;
        return true;
      });
      if (result is _Rejected) request.response.persistentConnection = false;
      switch (result) {
        case _Received(:final text):
          await accept(text);
        case _Rejected.tooLarge:
          await _tooLarge(request);
        case _Rejected.busy:
          await _busy(request);
        case _Rejected.invalid:
          await replyError(
            request,
            status: HttpStatus.badRequest,
            code: 'invalid_request',
            message: 'Expected a UTF-8 request body.',
          );
        case _Rejected.timedOut:
          await replyError(
            request,
            status: HttpStatus.requestTimeout,
            code: 'request_timeout',
            message: 'Request upload timed out.',
          );
      }
    } finally {
      _held -= charged;
      _active--;
      // Cancelling an unread body can tear down the socket before the
      // rejection reaches the client.
      await chunks.cancel();
    }
  }

  Future<_Read> _read(
    StreamIterator<List<int>> chunks,
    bool Function(int) reserve,
  ) async {
    final bytes = BytesBuilder(copy: false);
    final timer = Stopwatch()..start();
    try {
      while (await chunks.moveNext().timeout(deadline - timer.elapsed)) {
        final size = bytes.length + chunks.current.length;
        if (size > limit) return _Rejected.tooLarge;
        if (!reserve(size)) return _Rejected.busy;
        bytes.add(chunks.current);
      }
      return _Received(utf8.decode(bytes.takeBytes()));
    } on FormatException {
      return _Rejected.invalid;
    } on TimeoutException {
      return _Rejected.timedOut;
    }
  }

  Future<void> _tooLarge(HttpRequest request) => replyError(
    request,
    status: HttpStatus.requestEntityTooLarge,
    code: 'body_too_large',
    message: 'Request body exceeds $limit bytes.',
  );

  Future<void> _busy(HttpRequest request) => replyError(
    request,
    status: HttpStatus.serviceUnavailable,
    code: 'server_busy',
    message: 'Too many request bytes in flight.',
  );
}

sealed class _Read {}

final class _Received implements _Read {
  _Received(this.text);
  final String text;
}

enum _Rejected implements _Read { invalid, tooLarge, busy, timedOut }
