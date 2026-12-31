import 'dart:async';

import 'package:cancellation/cancellation.dart';
import 'package:file/memory.dart';
import 'package:file_verification/file_verification.dart';
import 'package:test/test.dart';

void main() {
  late CancellationTokenSource owner;
  late FileHashRequests requests;
  late FileHasher client;

  setUp(() {
    owner = CancellationTokenSource();
    requests = FileHashRequests(cancellation: owner.token);
    client = requests.client;
  });

  tearDown(() => requests.close());

  Future<FileHashResult> hash(
    String path, {
    CancellationToken cancellation = CancellationToken.none,
  }) => client.sha256Of(
    MemoryFileSystem.test().file(path),
    cancellation: cancellation,
  );

  test('each digest returns only to its own waiting file', () async {
    final calls = <FileHashRequest>[];
    final gotBoth = Completer<void>();
    requests.events.listen((request) {
      calls.add(request);
      if (calls.length == 2) gotBoth.complete();
    });

    final first = hash('/first');
    final second = hash('/second');
    await gotBoth.future;
    expect(calls.map((c) => c.path), ['/first', '/second']);
    calls.last.respond(const FileHashed('second'));
    expect((await second as FileHashed).digest, 'second');
    calls.last.respond(const FileHashed('stale'));
    calls.first.respond(const FileHashed('first'));
    expect((await first as FileHashed).digest, 'first');
  });

  test('the owner can stop a running check', () async {
    final event = requests.events.first;
    final waiting = hash('/asset');
    final request = await event;
    expect(request.cancellation.isCancellationRequested, isFalse);
    owner.cancel();
    await request.cancellation.cancelled;
    request.respond(const FileHashCancelled());
    expect(await waiting, isA<FileHashCancelled>());
  });

  test('a late success after worker cancellation is discarded', () async {
    final worker = CancellationTokenSource();
    final event = requests.events.first;
    final waiting = hash('/asset', cancellation: worker.token);
    final request = await event;
    worker.cancel();
    request.respond(const FileHashed('late'));
    expect(await waiting, isA<FileHashCancelled>());
  });

  test('a cancelled worker never asks for a hash', () async {
    owner.cancel();
    expect(
      await hash('/asset', cancellation: owner.token),
      isA<FileHashCancelled>(),
    );
  });

  test('an unhandled request fails instead of stalling the worker', () async {
    expect(await hash('/unhandled'), isA<FileHashFailed>());
  });
}
