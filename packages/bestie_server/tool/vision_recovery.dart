part of 'vision_probe.dart';

/// Permit both checks around encoding, then interrupt in the first native
/// post-decode callback. No event-loop scheduling is involved.
final class _Interrupt implements IsolateCancellationToken {
  final _done = Completer<void>();
  int polls = 0;

  @override
  bool get isCancellationRequested {
    if (++polls == 3) _done.complete();
    return _done.isCompleted;
  }

  @override
  Future<void> get cancelled => _done.future;
}

void _exerciseRecovery(Context context, PromptPrepared input) {
  final pool = LeaseAllocator(context: context);
  final scheduler = BatchingSequenceScheduler(
    sequences: context.sequences,
    allocator: pool,
    contextCheckpointCount: LlamaServerDefaults.contextCheckpoints,
  );
  final prompt = input.prompt;
  final span = prompt.embeddings.single;

  Lease primary() =>
      (pool.reservePrimary(sampling: _sampling) as ReservePrimarySucceeded)
          .lease;
  ReserveSubagentResult claim(int size) =>
      pool.reserveSubagent(contextSize: size, sampling: _sampling);

  SequenceMaterializeResult step(
    SequenceMaterializeRequest request, [
    _Interrupt? token,
  ]) => scheduler
      .stepBatch(materializes: [request], cancellationToken: token)
      .materializes[request.lease]!;

  SequenceMaterializeSucceeded finish(SequenceMaterializeRequest request) {
    for (var i = 0; i < 32; i++) {
      final result = step(request);
      if (result is SequenceMaterializeSucceeded) return result;
      _check(
        result is SequenceMaterializeAdvanced,
        'Prefill stalled at $result.',
      );
    }
    throw StateError('Prompt did not finish.');
  }

  SequenceMaterializeRequest request(Lease lease) => SequenceMaterializeRequest(
    lease: lease,
    tokens: prompt.tokens,
    embeddings: prompt.embeddings,
    resources: input.resources,
  );

  int cursor(Lease lease) =>
      (context.sequences.kvSnapshot() as KvSnapshotSucceeded).snapshot.sequences
          .singleWhere((s) => s.sequenceId == lease.sequence.id)
          .positionMax +
      1;

  void checkCapacity(int occupied) {
    final available = pool.contextSize - pool.activeSubagentClaims - occupied;
    final extra = claim(available + 1);
    _check(
      extra is ReserveLeaseFailed &&
          extra.reason == ReserveLeaseFailureReason.insufficientClaimSpace,
      'One extra row was admitted.',
    );
    final exact = claim(available) as ReserveSubagentSucceeded;
    _check(
      scheduler.release(exact.lease) is ReleaseLeaseSucceeded,
      'Could not release exact claim.',
    );
  }

  List<int> sample(Lease lease) {
    final tokens = <int>[];
    while (tokens.length < 4) {
      final result =
          scheduler
                  .stepBatch(
                    samples: [SequenceSampleRequest(lease: lease)],
                  )
                  .samples[lease]!
              as SequenceSampleSucceeded;
      switch (result.result) {
        case SampleSequenceStopped():
          return tokens;
        case SampleSequenceToken(:final token):
          tokens.add(token);
      }
    }
    return tokens;
  }

  final clean = primary();
  final reference = finish(request(clean));
  final end = prompt.positionAt(prompt.length);
  _check(
    reference.positionMax + 1 == end && cursor(clean) == end,
    'Wrong native cursor.',
  );
  checkCapacity(prompt.length);
  final referenceTokens = sample(clean);
  _check(referenceTokens.isNotEmpty, 'Expected a generated response.');
  _check(
    scheduler.release(clean) is ReleaseLeaseSucceeded,
    'Could not release reference.',
  );
  final recovering = primary();
  final peer = (claim(128) as ReserveSubagentSucceeded).lease;
  final neighbor = SequenceMaterializeRequest(
    lease: peer,
    tokens: prompt.tokens.sublist(0, 8),
  );
  finish(neighbor);
  final before = cursor(peer);
  Uint8List snapshot() =>
      (context.sequences.readCheckpoint(peer.sequence.id)
              as ReadCheckpointSucceeded)
          .bytes;
  final original = snapshot();
  void checkPeer() {
    final current = snapshot();
    _check(
      cursor(peer) == before && current.length == original.length,
      'Peer state changed.',
    );
    for (var i = 0; i < current.length; i++) {
      if (current[i] != original[i]) {
        throw StateError('Peer checkpoint differs at $i.');
      }
    }
  }

  final work = request(recovering);
  _check(
    pool.reservePrompt(recovering, prompt.length),
    'Could not reserve image.',
  );
  final account = pool.account(recovering);
  while (account.committed < span.start) {
    _check(
      step(work) is SequenceMaterializeAdvanced,
      'Could not prefill text.',
    );
  }
  final interrupted = step(work, _Interrupt());
  _check(
    interrupted is SequenceMaterializeFailed &&
        interrupted.reason == SequenceSchedulerFailureReason.cancelled,
    'Decode was not interrupted.',
  );
  account.settle();
  _check(
    account.committed == span.start && account.protectedTokens == span.end,
    'Partial image lost its reservation.',
  );
  checkCapacity(span.end);
  checkPeer();
  _check(cursor(recovering) > span.start, 'No partial image was written.');
  _check(
    pool.reservePrompt(recovering, prompt.length),
    'Cannot reserve retry.',
  );
  final retry = finish(work);
  account.settle();
  _check(
    retry.materialization.strategy == MaterializationStrategy.rebuild &&
        account.committed == prompt.length &&
        account.reserved == 0 &&
        cursor(recovering) == end,
    'Recovery failed to rebuild.',
  );
  _check(
    sample(recovering).join(',') == referenceTokens.join(','),
    'Recovered token differs from clean run.',
  );
  checkPeer();
  _check(
    scheduler.release(peer) is ReleaseLeaseSucceeded &&
        scheduler.release(recovering) is ReleaseLeaseSucceeded,
    'Could not release leases.',
  );
  stdout.writeln(
    'Recovery passed for ${prompt.length} rows and $end positions.',
  );
}
