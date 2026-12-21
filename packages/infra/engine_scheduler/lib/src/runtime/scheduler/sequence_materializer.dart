part of 'sequence_scheduler.dart';

final class _SequenceMaterializer {
  _SequenceMaterializer({required BatchingSequenceScheduler owner})
    : _owner = owner;

  final BatchingSequenceScheduler _owner;
  final _prefillSlicer = FairPrefillSlicer();

  Sequences get _sequences => _owner._sequences;

  Allocator get _allocator => _owner._allocator;

  SequenceLedger get _ledger => _owner._ledger;

  int get _contextCheckpointCount => _owner._contextCheckpointCount;

  int get _nSwa => _allocator.nSwa;

  bool get _isRecurrent => _allocator.isRecurrent;

  /// Minimum prefix growth between successive checkpoint captures. Anchors any
  /// denser than this only overlap sliding windows without adding reach.
  static const int _checkpointMinStep = 256;

  List<_MaterializePrefillPlan> planBatch(
    List<SequenceMaterializeRequest> requests,
    Map<Lease, SequenceMaterializeResult> results,
  ) {
    final prefillPlans = <_MaterializePrefillPlan>[];
    for (final request in requests) {
      final plan = _planMaterialization(request);
      switch (plan) {
        case _MaterializeReady(:final result):
          results[request.lease] = result;
        case _MaterializePrefillPlan():
          prefillPlans.add(plan);
      }
    }

    return prefillPlans;
  }

  _MaterializePlan _planMaterialization(SequenceMaterializeRequest request) {
    final lease = request.lease;
    final prompt = request.prompt;
    if (!prompt.valid) {
      return const _MaterializeReady(
        SequenceMaterializeFailed(
          reason: SequenceSchedulerFailureReason.invalidPrompt,
        ),
      );
    }
    if (!_allocator.owns(lease)) {
      return const _MaterializeReady(
        SequenceMaterializeFailed(
          reason: SequenceSchedulerFailureReason.unknownLease,
        ),
      );
    }
    final limit = _allocator.effectiveLimitFor(lease);
    if (prompt.length > limit) {
      return _MaterializeReady(
        SequenceMaterializeDeferred(
          reason: _allocator.account(lease).committed >= limit
              ? SequenceSchedulerDeferralReason.effectiveLimitReached
              : SequenceSchedulerDeferralReason
                    .requestWouldExceedEffectiveLimit,
        ),
      );
    }
    final previous = _ledger.materializationFor(lease);

    if (previous == null) {
      if (_ledger.isDirty(lease)) {
        return _planMaterializeRebuild(request);
      }
      return _planMaterializePrefill(
        request,
        startOffset: 0,
        strategy: MaterializationStrategy.fullPrefill,
      );
    }

    final common = prompt.commonPrefix(previous.prompt);
    final samePrompt =
        common == prompt.length && common == previous.prompt.length;
    final reusable = common.clamp(0, previous.materializedTokenCount);
    if (reusable == 0 && !samePrompt) return _planMaterializeRebuild(request);

    if (reusable > 0) {
      switch (_sequences.kvSnapshot()) {
        case final KvSnapshotFailed failure:
          return _MaterializeReady(
            SequenceMaterializeFailed(
              reason: SequenceSchedulerFailureReason.backendFailure,
              backendFailure: SequenceSnapshotBackendFailed(failure),
            ),
          );
        case KvSnapshotSucceeded(:final snapshot):
          final resident = snapshot.sequences
              .where((state) => state.sequenceId == lease.sequence.id)
              .firstOrNull;
          if (resident == null ||
              !_residentHoldsPrefix(resident, prompt, reusable)) {
            return _planMaterializeViaCheckpoint(
                  request,
                  previous: previous,
                  reusable: reusable,
                ) ??
                _planMaterializeRebuild(request);
          }
      }
    }

    if (samePrompt) {
      if (!previous.isComplete) {
        return _planMaterializePrefill(
          request,
          startOffset: previous.materializedTokenCount,
          strategy: previous.strategy,
          reusedTokenCount: previous.reusedTokenCount,
          resumes: true,
        );
      }

      // Without logits, the last token is evaluated again as for a
      // truncation instead of rebuilding the whole sequence.
      final logitsTicket = _ledger.logitsTicketFor(lease);
      if (logitsTicket != null) {
        return _MaterializeReady(
          _ledger.recordMaterialization(
            lease,
            prompt,
            positionMin: 0,
            positionMax: previous.positionMax,
            materializedTokenCount: prompt.length,
            logitsTicket: logitsTicket,
            strategy: MaterializationStrategy.prefixReuse,
            reusedTokenCount: prompt.length,
          ),
        );
      }
    }

    // A pure truncation reuses the whole new prompt, but the retained tail no
    // longer carries logits. Re-evaluate the final token so the prefill yields
    // a fresh logits ticket to sample from.
    final startOffset = reusable == prompt.length ? reusable - 1 : reusable;

    final droppedTail = startOffset < previous.materializedTokenCount;
    if (droppedTail) {
      // Recurrent memory (SSM / Gated DeltaNet) cannot partially rewind, so the
      // divergent tail can never be trimmed in place. Restore a full-state
      // checkpoint at or below the divergence, or rebuild from zero — the same
      // recovery a risen SWA floor takes.
      if (_isRecurrent) {
        return _planMaterializeViaCheckpoint(
              request,
              previous: previous,
              reusable: reusable,
            ) ??
            _planMaterializeRebuild(request);
      }
      final failure = _dropDivergentTail(
        lease,
        start: startOffset,
        end: previous.prompt.positionAt(previous.materializedTokenCount),
        prompt: prompt,
      );
      if (failure != null) return _MaterializeReady(failure);
    }

    return _planMaterializePrefill(
      request,
      startOffset: startOffset,
      strategy: droppedTail
          ? MaterializationStrategy.divergentReuse
          : MaterializationStrategy.prefixReuse,
    );
  }

  SequenceMaterializeFailed? _dropDivergentTail(
    Lease lease, {
    required int start,
    required int end,
    required PreparedPrompt prompt,
  }) {
    final removed = _sequences.removeRange(
      lease.sequence.id,
      start: prompt.positionAt(start),
      end: end,
    );
    if (removed case final RemoveRangeFailed failed) {
      _ledger.markDirty(lease);
      return SequenceMaterializeFailed(
        reason: SequenceSchedulerFailureReason.backendFailure,
        backendFailure: SequenceRemoveRangeBackendFailed(failed),
      );
    }

    final rebuilt = _sequences.rebuildSampler(
      lease.sequence.id,
      prompt.samplerPrefix(start),
    );
    if (rebuilt case final RebuildSamplerFailed failed) {
      _ledger.markDirty(lease);
      return SequenceMaterializeFailed(
        reason: SequenceSchedulerFailureReason.backendFailure,
        backendFailure: SequenceRebuildSamplerBackendFailed(failed),
      );
    }

    _allocator.account(lease).commit(start);
    _ledger
      ..invalidateLogits(lease)
      ..invalidateCheckpointsAbove(lease, start);
    return null;
  }

  // On a sliding-window model a risen SWA floor forces a rebuild-from-zero.
  // When a clean checkpoint anchors the reusable prefix we instead restore its
  // partial state and reprocess forward from it — turning a full re-prefill
  // into a partial one and regenerating exact sliding-window state for the
  // tail. Returns null (fall through to rebuild) when no anchor is available;
  // on a backend mutation failure it surfaces the failure directly.
  _MaterializePlan? _planMaterializeViaCheckpoint(
    SequenceMaterializeRequest request, {
    required SequenceMaterialization previous,
    required int reusable,
  }) {
    if ((!_isRecurrent && _nSwa <= 0) || _contextCheckpointCount <= 0) {
      return null;
    }

    final lease = request.lease;
    // Restoring state does not restore logits. Leave the final text row
    // for a fresh decode even when the entire prompt matches.
    final checkpoint = _ledger._findCheckpoint(
      lease,
      maxTokenCount: reusable == request.prompt.length
          ? reusable - 1
          : reusable,
    );
    if (checkpoint == null) return null;

    final id = lease.sequence.id;
    final restored = _sequences.restoreCheckpoint(id, checkpoint.bytes);
    if (restored case RestoreCheckpointFailed()) {
      _ledger.markDirty(lease);
      return _planMaterializeRebuild(request);
    }

    // On a recurrent model the full-state restore already replaced the whole
    // sequence, so there is no stale tail to drop.
    // Only a partial-state (SWA `PARTIAL_ONLY`) restore leaves the full-
    // attention cells past the anchor resident; those must be trimmed so the
    // reprocess writes fresh cells instead of duplicating positions.
    if (!_isRecurrent &&
        checkpoint.tokenCount < previous.materializedTokenCount) {
      final removed = _sequences.removeRange(
        id,
        start: checkpoint.extent.positionCount,
        end: previous.prompt.positionAt(previous.materializedTokenCount),
      );
      if (removed case final RemoveRangeFailed failed) {
        _ledger.markDirty(lease);
        return _MaterializeReady(
          SequenceMaterializeFailed(
            reason: SequenceSchedulerFailureReason.backendFailure,
            backendFailure: SequenceRemoveRangeBackendFailed(failed),
          ),
        );
      }
    }

    final rebuilt = _sequences.rebuildSampler(
      id,
      request.prompt.samplerPrefix(checkpoint.tokenCount),
    );
    if (rebuilt case final RebuildSamplerFailed failed) {
      _ledger.markDirty(lease);
      return _MaterializeReady(
        SequenceMaterializeFailed(
          reason: SequenceSchedulerFailureReason.backendFailure,
          backendFailure: SequenceRebuildSamplerBackendFailed(failed),
        ),
      );
    }

    _allocator.account(lease).commit(checkpoint.tokenCount);
    _ledger
      ..invalidateLogits(lease)
      ..invalidateCheckpointsAbove(lease, checkpoint.tokenCount);
    return _planMaterializePrefill(
      request,
      startOffset: checkpoint.tokenCount,
      strategy: MaterializationStrategy.checkpointRestore,
    );
  }

  _MaterializePlan _planMaterializePrefill(
    SequenceMaterializeRequest request, {
    required int startOffset,
    required MaterializationStrategy strategy,
    int? reusedTokenCount,
    bool resumes = false,
  }) {
    return _MaterializePrefillPlan(
      resources: request.resources,
      lease: request.lease,
      prompt: request.prompt,
      startOffset: startOffset,
      strategy: strategy,
      reusedTokenCount: reusedTokenCount ?? startOffset,
      resumes: resumes,
    );
  }

  /// Records every plan that starts a materialization as advanced to its
  /// start offset, decoding nothing, so the caller learns how much of the
  /// prompt is already resident before the first slice runs. Returns the
  /// plans that resume one, which go on to be sliced.
  List<_MaterializePrefillPlan> _announceFreshPlans(
    List<_MaterializePrefillPlan> plans,
    Map<Lease, SequenceMaterializeResult> results,
  ) {
    final resumed = <_MaterializePrefillPlan>[];
    for (final plan in plans) {
      if (plan.resumes) {
        final span = plan.nextEmbedding;
        final input = plan.resources;
        if (span != null &&
            span.start == plan.startOffset &&
            input is BackgroundEmbeddings &&
            input.needsEncoding(span)) {
          results[plan.lease] = SequenceEncodingRequired(input, span);
          continue;
        }
        resumed.add(plan);
        continue;
      }
      results[plan.lease] = _ledger.recordMaterialization(
        plan.lease,
        plan.prompt,
        positionMin: plan.prompt.positionAt(plan.startOffset),
        positionMax: plan.prompt.positionAt(plan.startOffset) - 1,
        materializedTokenCount: plan.startOffset,
        strategy: plan.strategy,
        reusedTokenCount: plan.reusedTokenCount,
      );
    }
    return resumed;
  }

  _MaterializePlan _planMaterializeRebuild(SequenceMaterializeRequest request) {
    final prepared = _prepareRebuild(request.lease);
    if (prepared != null) return _MaterializeReady(prepared);
    return _planMaterializePrefill(
      request,
      startOffset: 0,
      strategy: MaterializationStrategy.rebuild,
    );
  }

  void _uncertainPrefill(_SlicedMaterializePlan plan) {
    final lease = plan.plan.lease;
    _allocator.account(lease).holdUntilRecovery(plan.startOffset + plan.rows);
    _ledger.markDirty(lease);
  }

  void _recordPrefillResult(
    _SlicedMaterializePlan plan,
    PrefillSequenceResult? result,
    Map<Lease, SequenceMaterializeResult> results,
  ) {
    final lease = plan.plan.lease;
    if (result == null ||
        result.extent.tokenCount != plan.rows ||
        result.positionMin != plan.plan.prompt.positionAt(plan.startOffset) ||
        result.nextPosition !=
            plan.plan.prompt.positionAt(plan.startOffset + plan.rows)) {
      _uncertainPrefill(plan);
      results[lease] = const SequenceMaterializeFailed(
        reason: SequenceSchedulerFailureReason.missingBatchResult,
      );
      return;
    }
    final logitsTicket = switch (result) {
      PrefillSequenceWithLogitsSucceeded(:final logitsTicket) => logitsTicket,
      PrefillSequenceSucceeded() => null,
    };
    final materializedTokenCount = plan.startOffset + result.extent.tokenCount;
    _allocator.account(lease).commit(materializedTokenCount);
    if (plan.isFinalSlice && logitsTicket == null) {
      _ledger.markDirty(lease);
      results[lease] = const SequenceMaterializeFailed(
        reason: SequenceSchedulerFailureReason.missingLogitsTicket,
      );
      return;
    }
    results[lease] = _ledger.recordMaterialization(
      lease,
      plan.plan.prompt,
      positionMin: result.positionMin,
      positionMax: result.positionMax,
      materializedTokenCount: materializedTokenCount,
      logitsTicket: plan.isFinalSlice ? logitsTicket : null,
      strategy: plan.plan.strategy,
      reusedTokenCount: plan.plan.reusedTokenCount,
    );
    _maybeCaptureCheckpoint(
      lease,
      PromptExtent(
        tokenCount: materializedTokenCount,
        positionCount: result.nextPosition,
      ),
    );
  }

  // Captures a state anchor once a completed prefix has settled. Every reuse
  // path here is a clean forward decode, so the captured state faithfully
  // seeds a future restore.
  void _maybeCaptureCheckpoint(Lease lease, PromptExtent extent) {
    if ((!_isRecurrent && _nSwa <= 0) || _contextCheckpointCount <= 0) return;
    final last = _ledger.lastCheckpointTokenCountFor(lease) ?? 0;
    if (extent.tokenCount - last < _checkpointMinStep) return;
    final read = _sequences.readCheckpoint(lease.sequence.id);
    if (read case ReadCheckpointSucceeded(:final bytes) when bytes.isNotEmpty) {
      _ledger._putCheckpoint(
        lease,
        _Checkpoint(extent: extent, bytes: bytes),
        maxCount: _contextCheckpointCount,
      );
    }
  }

  List<_SlicedMaterializePlan> _sliceMaterializePlans(
    List<_MaterializePrefillPlan> plans,
    Map<Lease, SequenceMaterializeResult> results, {
    required int maxPrefillRows,
  }) {
    // An embedding group owns one scheduler step. Its native evaluator
    // may run multiple batches, so individual rows cannot be retried.
    for (final plan in plans) {
      final embedding = plan.nextEmbedding;
      if (embedding == null || embedding.start != plan.startOffset) continue;
      for (final other in plans) {
        if (other != plan) {
          results[other.lease] = const SequenceMaterializeDeferred(
            reason: SequenceSchedulerDeferralReason.batchCapacityExhausted,
          );
        }
      }
      return [
        _SlicedMaterializePlan(
          plan: plan,
          startOffset: plan.startOffset,
          tokens: Int64List(0),
          embedding: embedding,
          isFinalSlice: false,
        ),
      ];
    }

    final counts = _prefillSlicer.allocate(
      maxBatchTokens: maxPrefillRows,
      streams: [
        for (final plan in plans)
          FairPrefillStream(
            key: plan.lease,
            remainingTokenCount:
                (plan.nextEmbedding?.start ?? plan.prompt.length) -
                plan.startOffset,
            weight: _allocator.effectiveLimitFor(plan.lease),
          ),
      ],
    );
    final sliced = <_SlicedMaterializePlan>[];
    for (var index = 0; index < plans.length; index++) {
      final plan = plans[index];
      final sliceLength = counts[index];
      if (sliceLength == 0) {
        results[plan.lease] = const SequenceMaterializeDeferred(
          reason: SequenceSchedulerDeferralReason.batchCapacityExhausted,
        );
        continue;
      }
      final end = plan.startOffset + sliceLength;
      sliced.add(
        _SlicedMaterializePlan(
          plan: plan,
          startOffset: plan.startOffset,
          tokens: plan.prompt.tokens.sublist(
            plan.prompt.textOffset(plan.startOffset),
            plan.prompt.textOffset(end),
          ),
          isFinalSlice: end == plan.prompt.length,
        ),
      );
    }
    return sliced;
  }

  /// A sliding window can evict old positions while the charged prefix
  /// remains reusable. Embeddings can share their temporal coordinate.
  bool _residentHoldsPrefix(
    SequenceKvState resident,
    PreparedPrompt prompt,
    int length,
  ) {
    if (_nSwa > 0 &&
        resident.positionMin > 0 &&
        resident.positionMin + _nSwa > prompt.positionAt(length)) {
      return false;
    }
    return resident.positionMax >= prompt.minimumCeiling(length);
  }

  SequenceMaterializeFailed? _prepareRebuild(Lease lease) {
    final clear = _sequences.clear(lease.sequence.id);
    if (clear case final ClearSequenceFailed failed) {
      return SequenceMaterializeFailed(
        reason: SequenceSchedulerFailureReason.backendFailure,
        backendFailure: SequenceClearBackendFailed(failed),
      );
    }
    _ledger.forget(lease);
    _allocator.account(lease).commit(0);

    final rebuild = _sequences.rebuildSampler(lease.sequence.id, Int64List(0));
    if (rebuild case final RebuildSamplerFailed failed) {
      return SequenceMaterializeFailed(
        reason: SequenceSchedulerFailureReason.backendFailure,
        backendFailure: SequenceRebuildSamplerBackendFailed(failed),
      );
    }
    return null;
  }
}
