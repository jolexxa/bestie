import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:engine_completions/src/agent_sequence_session.dart';
import 'package:engine_completions/src/models/completion_models.dart';
import 'package:engine_completions/src/stop_matcher.dart';
import 'package:engine_protocol/engine_protocol.dart';
import 'package:engine_scheduler/engine_scheduler.dart';
import 'package:engine_templates/engine_templates.dart';
import 'package:tool_protocol/tool_protocol.dart';

enum EngineCompletionTurnPhase { materializing, encoding, decoding, settled }

/// One completion running on a session's sequence: first its prompt is
/// materialized, then one token is sampled per scheduler step until the model
/// stops.
final class EngineCompletionTurn {
  EngineCompletionTurn({
    required this.session,
    required this.prompt,
    required StreamParserSession parser,
    required Detokenizer detokenizer,
    required CallIdMinter callIdMinter,
    required StopMatcher stops,
    required int? maxTokens,
    this.resources,
    void Function()? wake,
  }) : _parser = parser,
       _detokenizer = detokenizer,
       _callIdMinter = callIdMinter,
       _stops = stops,
       _maxTokens = maxTokens {
    _events.onCancel = () {
      final parked = phase == EngineCompletionTurnPhase.encoding;
      phase = EngineCompletionTurnPhase.settled;
      if (parked) wake?.call();
    };
  }

  final AgentSequenceSession session;
  final PreparedPrompt prompt;
  final PreparedEmbeddings? resources;
  final StreamParserSession _parser;
  final Detokenizer _detokenizer;
  final CallIdMinter _callIdMinter;
  final StopMatcher _stops;
  final int? _maxTokens;
  final _events = StreamController<EngineCompletionEvent>();
  final _utf8 = Utf8StreamDecoder();
  final _generated = <TokenId>[];
  final Stopwatch _stopwatch = clock.stopwatch()..start();
  var _cachedTokens = 0;
  SequenceMaterialization? _prefill;
  Duration _promptTime = Duration.zero;
  var _unreportedTokens = 0;
  final _calls = <EngineCompletionToolCalled>[];
  final _sourceIds = <String>{};

  EngineCompletionTurnPhase phase = EngineCompletionTurnPhase.materializing;

  Stream<EngineCompletionEvent> get events => _events.stream;

  /// The prompt plus every token generated so far, which is what the
  /// sequence must hold for the next sample.
  SequenceMaterializeRequest get materializeRequest =>
      SequenceMaterializeRequest(
        lease: session.lease,
        tokens: _generated.isEmpty
            ? prompt.tokens
            : Int64List.fromList([...prompt.tokens, ..._generated]),
        embeddings: prompt.embeddings,
        resources: resources,
      );

  SequenceSampleRequest get sampleRequest =>
      SequenceSampleRequest(lease: session.lease);

  void acceptMaterialize(SequenceMaterializeResult result) {
    switch (result) {
      case SequenceEncodingRequired():
        phase = EngineCompletionTurnPhase.encoding;
        reportImageStage(ImageStage.queued);
      case SequenceMaterializeSucceeded(:final materialization):
        if (_generated.isEmpty) _prefilled(materialization);
        phase = EngineCompletionTurnPhase.decoding;
      case SequenceMaterializeAdvanced(:final materialization):
        if (_generated.isEmpty) _reportPrefill(materialization);
      case SequenceMaterializeDeferred(:final reason):
        _deferMaterialize(reason);
      case SequenceMaterializeFailed(:final reason):
        fail(EngineCompletionFailure.engineFailed, reason.name);
    }
  }

  void acceptEncoding(EncodingResult result) {
    if (phase != EngineCompletionTurnPhase.encoding) return;
    switch (result) {
      case EncodingSucceeded():
        phase = EngineCompletionTurnPhase.materializing;
      case EncodingFailed(:final message):
        fail(EngineCompletionFailure.engineFailed, message);
    }
  }

  void _prefilled(SequenceMaterialization materialization) {
    _cachedTokens = materialization.reusedTokenCount;
    _promptTime = _stopwatch.elapsed;
    _reportPrefill(materialization);
  }

  void reportImageStage(ImageStage stage) {
    final last = _prefill;
    if (last != null) _reportPrefill(last, stage);
  }

  void _reportPrefill(
    SequenceMaterialization materialization, [
    ImageStage? stage,
  ]) {
    _prefill = materialization;
    _events.add(
      EngineCompletionPrefillProgressed(
        imageStage: stage,
        total: materialization.prompt.length,
        cached: materialization.reusedTokenCount,
        processed: materialization.materializedTokenCount,
        elapsed: _stopwatch.elapsed,
      ),
    );
  }

  void _deferMaterialize(SequenceSchedulerDeferralReason reason) {
    switch (reason) {
      case SequenceSchedulerDeferralReason.effectiveLimitReached ||
          SequenceSchedulerDeferralReason.requestWouldExceedEffectiveLimit:
        fail(EngineCompletionFailure.contextExceeded, reason.name);
      case SequenceSchedulerDeferralReason.logitsUnavailable ||
          SequenceSchedulerDeferralReason.batchCapacityExhausted ||
          SequenceSchedulerDeferralReason.backendBackpressure:
        break;
    }
  }

  void acceptSample(SequenceSampleResult result) {
    switch (result) {
      case SequenceSampleSucceeded(result: SampleSequenceToken(:final token)):
        _acceptToken(token);
      case SequenceSampleSucceeded(result: SampleSequenceStopped(:final token)):
        final endToken = switch (_detokenizer.detokenize(
          DetokenizeRequest(token: token),
        )) {
          DetokenizeSucceeded(:final bytes) => utf8.decode(
            bytes,
            allowMalformed: true,
          ),
          DetokenizeFailed() => null,
        };
        _finish(EngineCompletionStopReason.stop, endToken: endToken);
      case SequenceSampleDeferred(:final reason):
        _deferSample(reason);
      case SequenceSampleFailed(:final reason):
        fail(EngineCompletionFailure.engineFailed, reason.name);
    }
  }

  void _deferSample(SequenceSchedulerDeferralReason reason) {
    switch (reason) {
      case SequenceSchedulerDeferralReason.effectiveLimitReached ||
          SequenceSchedulerDeferralReason.requestWouldExceedEffectiveLimit:
        _finish(EngineCompletionStopReason.length);
      case SequenceSchedulerDeferralReason.logitsUnavailable:
        phase = EngineCompletionTurnPhase.materializing;
      case SequenceSchedulerDeferralReason.batchCapacityExhausted ||
          SequenceSchedulerDeferralReason.backendBackpressure:
        break;
    }
  }

  void _acceptToken(TokenId token) {
    _generated.add(token);
    _unreportedTokens++;
    switch (_detokenizer.detokenize(DetokenizeRequest(token: token))) {
      case DetokenizeSucceeded(:final bytes):
        _scan(_utf8.add(bytes));
      case DetokenizeFailed(:final message):
        fail(EngineCompletionFailure.engineFailed, message);
    }
  }

  void _scan(String text) {
    switch (_stops.add(text)) {
      case StopMatched(:final released, :final stop):
        _parse(released, tokenCount: 1);
        _utf8.flush();
        _finish(EngineCompletionStopReason.stop, endToken: stop);
      case StopUnmatched(:final released):
        _parse(released, tokenCount: 1);
        if (_generated.length == _maxTokens) {
          _finish(EngineCompletionStopReason.length);
        }
    }
  }

  void _finish(EngineCompletionStopReason reason, {String? endToken}) {
    if (phase == EngineCompletionTurnPhase.settled) return;
    _parse('${_utf8.flush()}${_stops.flush()}', tokenCount: 0);
    _emitAll(_parser.finish(endToken: endToken));
    if (phase == EngineCompletionTurnPhase.settled) return;
    if (_calls.isNotEmpty && reason != EngineCompletionStopReason.stop) {
      return fail(
        EngineCompletionFailure.invalidToolCall,
        'Truncated tool call group.',
      );
    }
    _calls.forEach(_events.add);
    _settle(
      EngineCompletionFinished(
        reason: _calls.isNotEmpty
            ? EngineCompletionStopReason.toolCalls
            : reason,
        usage: EngineCompletionUsage(
          promptTokens: prompt.length,
          completionTokens: _generated.length,
          cachedTokens: _cachedTokens,
          promptTime: _promptTime,
          generationTime: _stopwatch.elapsed - _promptTime,
        ),
      ),
    );
  }

  /// Ends the completion early with [failure].
  void fail(EngineCompletionFailure failure, String message) {
    _settle(EngineCompletionFailed(failure: failure, message: message));
  }

  void _settle(EngineCompletionEvent last) {
    if (phase == EngineCompletionTurnPhase.settled) return;
    phase = EngineCompletionTurnPhase.settled;
    _events.add(last);
    unawaited(_events.close());
  }

  void _parse(String text, {required int tokenCount}) => _emitAll(
    _parser.add(StreamChunk(text: text, tokenCountDelta: tokenCount)),
  );

  void _emitAll(Iterable<ModelOutput> outputs) {
    for (final output in outputs) {
      if (phase == EngineCompletionTurnPhase.settled) return;
      switch (output) {
        case ModelTextDelta(:final text) when text.isNotEmpty:
          _events.add(EngineCompletionTextDelta(text, tokens: _takeTokens()));
        case ModelReasoningDelta(:final text) when text.isNotEmpty:
          _events.add(
            EngineCompletionReasoningDelta(text, tokens: _takeTokens()),
          );
        case ModelToolCallOutput(:final call):
          if (call.id.trim().isEmpty ||
              call.name.trim().isEmpty ||
              !_sourceIds.add(call.id)) {
            return fail(
              EngineCompletionFailure.invalidToolCall,
              'Ambiguous tool call identity.',
            );
          }
          _calls.add(
            EngineCompletionToolCalled(
              id: 'call_${_callIdMinter.mint()}',
              name: call.name,
              arguments: call.arguments,
              tokens: _takeTokens(),
            ),
          );
        case ModelToolCallUnparsed(:final rawText):
          return _settle(
            EngineCompletionFailed(
              failure: EngineCompletionFailure.invalidToolCall,
              message: 'Malformed or incomplete tool call.',
              rawToolCall: rawText,
            ),
          );
        case ModelStepFinished(:final reason)
            when reason != ModelStopReason.stop &&
                reason != ModelStopReason.toolCalls:
          return fail(
            EngineCompletionFailure.invalidToolCall,
            'Incomplete model output.',
          );
        case ModelTextDelta() ||
            ModelReasoningDelta() ||
            ModelTokensGenerated() ||
            ModelStepFinished():
          break;
      }
    }
  }

  /// The tokens generated since the last event that carried any.
  int _takeTokens() {
    final tokens = _unreportedTokens;
    _unreportedTokens = 0;
    return tokens;
  }
}
