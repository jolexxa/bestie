part of 'sequence_scheduler.dart';

final class SequenceLedger {
  final _materializations = <Lease, _LedgerMaterialization>{};
  final _logitsTickets = <Lease, LogitsTicket>{};
  final _dirtyMaterializations = <Lease>{};
  final _checkpoints = <Lease, List<_Checkpoint>>{};

  SequenceMaterialization? materializationFor(Lease lease) {
    return _materializations[lease]?.snapshot();
  }

  LogitsTicket? logitsTicketFor(Lease lease) => _logitsTickets[lease];

  bool isDirty(Lease lease) => _dirtyMaterializations.contains(lease);

  /// Drops everything recorded for [lease], including a pending rebuild.
  void forget(Lease lease) {
    _materializations.remove(lease);
    _logitsTickets.remove(lease);

    _checkpoints.remove(lease);
    _dirtyMaterializations.remove(lease);
  }

  /// The token count of the newest checkpoint held for [lease], or null when
  /// the ring is empty. Callers use it to space captures by a minimum step.
  int? lastCheckpointTokenCountFor(Lease lease) {
    final ring = _checkpoints[lease];
    if (ring == null || ring.isEmpty) return null;
    return ring.last.tokenCount;
  }

  /// The newest checkpoint whose captured prefix does not exceed
  /// [maxTokenCount] — the nearest clean anchor at or below the reusable
  /// prefix to reprocess forward from. Null when no checkpoint qualifies.
  _Checkpoint? _findCheckpoint(Lease lease, {required int maxTokenCount}) {
    final ring = _checkpoints[lease];
    if (ring == null) return null;
    _Checkpoint? best;
    for (final checkpoint in ring) {
      if (checkpoint.tokenCount <= maxTokenCount &&
          (best == null || checkpoint.tokenCount > best.tokenCount)) {
        best = checkpoint;
      }
    }
    return best;
  }

  void _putCheckpoint(
    Lease lease,
    _Checkpoint checkpoint, {
    required int maxCount,
  }) {
    if (maxCount <= 0) return;
    final ring = _checkpoints.putIfAbsent(lease, () => <_Checkpoint>[])
      ..removeWhere((held) => held.tokenCount == checkpoint.tokenCount)
      ..add(checkpoint)
      ..sort((first, second) => first.tokenCount.compareTo(second.tokenCount));
    while (ring.length > maxCount) {
      ring.removeAt(0);
    }
  }

  /// Drops any checkpoint reaching beyond [tokenCount]. Called after a tail
  /// drop re-bases positions: anything captured past the first re-based token
  /// no longer describes the live cache, as in llama.cpp's
  /// `pos_max > pos_next` reconciliation.
  void invalidateCheckpointsAbove(Lease lease, int tokenCount) {
    final ring = _checkpoints[lease];
    if (ring == null) return;
    ring.removeWhere((checkpoint) => checkpoint.tokenCount > tokenCount);
    if (ring.isEmpty) _checkpoints.remove(lease);
  }

  void markDirty(Lease lease) {
    forget(lease);
    _dirtyMaterializations.add(lease);
  }

  void invalidateLogits(Lease lease) {
    _logitsTickets.remove(lease);
  }

  void invalidateLogitsExcept(Iterable<Lease> retainedLeases) {
    final retained = retainedLeases.toList(growable: false);
    for (final lease in _logitsTickets.keys.toList(growable: false)) {
      if (retained.any((candidate) => identical(candidate, lease))) continue;
      invalidateLogits(lease);
    }
  }

  SequenceMaterializeProgress recordMaterialization(
    Lease lease,
    PreparedPrompt prompt, {
    required int positionMin,
    required int positionMax,
    required int materializedTokenCount,
    required MaterializationStrategy strategy,
    required int reusedTokenCount,
    LogitsTicket? logitsTicket,
  }) {
    final record = _LedgerMaterialization(
      tokens: _TokenBuffer.from(prompt.tokens),
      embeddings: List.unmodifiable(prompt.embeddings),
      materializedTokenCount: materializedTokenCount,
      positionMax: positionMax,
      strategy: strategy,
      reusedTokenCount: reusedTokenCount,
    );
    final materialization = record.snapshot();
    _dirtyMaterializations.remove(lease);
    _materializations[lease] = record;
    if (logitsTicket == null) {
      _logitsTickets.remove(lease);
      return SequenceMaterializeAdvanced(
        sequenceId: lease.sequence.id,
        positionMin: positionMin,
        positionMax: positionMax,
        materialization: materialization,
      );
    }
    _logitsTickets[lease] = logitsTicket;
    return SequenceMaterializeSucceeded(
      sequenceId: lease.sequence.id,
      positionMin: positionMin,
      positionMax: positionMax,
      materialization: materialization,
    );
  }

  void appendMaterializedToken(
    Lease lease,
    TokenId token,
    int positionMax,
    LogitsTicket logitsTicket,
  ) {
    final previous = _materializations[lease];
    if (previous == null) return;
    previous.appendToken(token, positionMax: positionMax);
    _logitsTickets[lease] = logitsTicket;
  }
}

final class _LedgerMaterialization {
  _LedgerMaterialization({
    required _TokenBuffer tokens,
    required this.embeddings,
    required this.materializedTokenCount,
    required this.positionMax,
    required this.strategy,
    required this.reusedTokenCount,
  }) : _tokens = tokens;

  final List<EmbeddingSpan> embeddings;
  final _TokenBuffer _tokens;
  int materializedTokenCount;
  int positionMax;
  final MaterializationStrategy strategy;
  final int reusedTokenCount;

  void appendToken(TokenId token, {required int positionMax}) {
    _tokens.append(token);
    materializedTokenCount++;
    this.positionMax = positionMax;
  }

  SequenceMaterialization snapshot() {
    return SequenceMaterialization(
      tokens: _tokens.toTokenizedString(),
      embeddings: embeddings,
      materializedTokenCount: materializedTokenCount,
      positionMax: positionMax,
      strategy: strategy,
      reusedTokenCount: reusedTokenCount,
    );
  }
}

/// Sliding-window or recurrent state captured at a complete chunk boundary.
final class _Checkpoint {
  const _Checkpoint({required this.extent, required this.bytes});
  final PromptExtent extent;
  int get tokenCount => extent.tokenCount;
  final Uint8List bytes;
}

final class _TokenBuffer {
  _TokenBuffer._(this._tokens, this.length);

  factory _TokenBuffer.from(TokenizedString tokens) {
    final copy = Int64List(tokens.length)..setRange(0, tokens.length, tokens);
    return _TokenBuffer._(copy, tokens.length);
  }

  Int64List _tokens;
  int length;

  void append(TokenId token) {
    _ensureCapacity(length + 1);
    _tokens[length] = token;
    length += 1;
  }

  TokenizedString toTokenizedString() {
    return Int64List(length)..setRange(0, length, _tokens);
  }

  void _ensureCapacity(int capacity) {
    if (capacity <= _tokens.length) return;
    final nextCapacity = _tokens.isEmpty ? 8 : _tokens.length * 2;
    _tokens = Int64List(nextCapacity)..setRange(0, length, _tokens);
  }
}
