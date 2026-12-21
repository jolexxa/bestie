import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:local_server/src/request_bodies.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

import '../helpers/mocks.dart';

void main() {
  HttpRequest upload(Stream<List<int>> chunks, {int length = -1}) {
    final request = MockHttpRequest();
    final response = MockHttpResponse();
    final headers = MockHttpHeaders();
    when(() => request.response).thenReturn(response);
    when(() => request.contentLength).thenReturn(length);
    when(() => response.headers).thenReturn(headers);
    when(response.close).thenAnswer((_) async {});
    when(
      () => request.listen(
        any(),
        onError: any(named: 'onError'),
        onDone: any(named: 'onDone'),
        cancelOnError: any(named: 'cancelOnError'),
      ),
    ).thenAnswer(
      (call) =>
          Function.apply(
                chunks.map(Uint8List.fromList).listen,
                call.positionalArguments,
                call.namedArguments,
              )
              as StreamSubscription<Uint8List>,
    );
    return request;
  }

  test(
    'limits declared and streamed lengths and rejects invalid bytes',
    () async {
      final bodies = RequestBodies(limit: 3, capacity: 4);
      for (final request in [
        upload(const Stream.empty(), length: 4),
        upload(
          Stream.fromIterable([
            [1, 2],
            [3, 4],
          ]),
        ),
      ]) {
        await bodies.handle(request, (_) async => fail('too large'));
        final response = request.response;
        verify(() => response.statusCode = 413);
      }
      final invalid = upload(Stream.value([255]));
      await bodies.handle(invalid, (_) async => fail('malformed UTF-8'));
      final response = invalid.response;
      verify(() => response.statusCode = 400);
    },
  );

  test('sends the rejection before cancelling an unfinished upload', () async {
    final events = <String>[];
    final input = StreamController<List<int>>(
      onCancel: () => events.add('cancel'),
    );
    addTearDown(input.close);
    final request = upload(input.stream);
    final response = request.response;
    when(response.close).thenAnswer((_) async {
      await Future<void>.value();
      events.add('sent');
    });
    input.add([1, 2, 3, 4]);

    await RequestBodies(limit: 3, capacity: 4).handle(
      request,
      (_) async => fail('too large'),
    );

    expect(events, ['sent', 'cancel']);
    verify(() => response.statusCode = 413);
    verify(() => response.persistentConnection = false);
  });

  test('retains capacity until completion and releases on failure', () async {
    final bodies = RequestBodies(limit: 3, capacity: 4);
    final release = Completer<void>();
    final started = Completer<void>();
    final holding = bodies.handle(
      upload(Stream.value([97, 98, 99]), length: 3),
      (text) async {
        expect(text, 'abc');
        started.complete();
        await release.future;
      },
    );
    await started.future;
    for (final length in [2, -1]) {
      final request = upload(Stream.value([1, 2]), length: length);
      await bodies.handle(request, (_) async => fail('over capacity'));
      final response = request.response;
      verify(() => response.statusCode = 503);
    }
    release.complete();
    await holding;
    await expectLater(
      bodies.handle(
        upload(Stream.value([1, 2, 3])),
        (_) async => throw StateError('cancelled'),
      ),
      throwsStateError,
    );
    await bodies.handle(
      upload(Stream.value([97, 98, 99])),
      (text) async => expect(text, 'abc'),
    );
  });

  test('abandons a stalled request', () async {
    final input = StreamController<List<int>>();
    final request = upload(input.stream);
    await RequestBodies(
      limit: 3,
      capacity: 4,
      deadline: Duration.zero,
    ).handle(request, (_) async => fail('timeout'));
    final response = request.response;
    verify(() => response.statusCode = 408);
    await input.close();
  });
}
