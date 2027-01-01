import 'dart:async';

import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// The tool calls one conversation is waiting on an answer for.
class PendingToolCalls {
  PendingToolCalls({
    required Sink<ToolCallRequest> requests,
    required ConversationLayout layout,
    required String conversationId,
    required String agentId,
  }) : _requests = requests,
       _layout = layout,
       _conversationId = conversationId,
       _agentId = agentId;

  final Sink<ToolCallRequest> _requests;

  /// Names where each call may spill.
  final ConversationLayout _layout;

  /// Which agent of which conversation this holder's spilled output belongs to.
  final String _conversationId;
  final String _agentId;

  /// This turn's answers, by tool call id. Held until the turn ends because
  /// the barrier looks them up long after they arrive.
  final Map<String, Future<ToolCallResponse>> _answers = {};

  final _artifacts = <String, ToolCallRequest>{};
  ToolCallRequest? artifact(String id) => _artifacts[id];

  final _generation = <String, Completer<void>>{};

  /// Calls still awaiting their terminal response, by tool call id.
  final Map<String, ToolCallRequest> _live = {};

  bool owns(ToolCallRequest request) =>
      identical(_live[request.call.id], request);

  /// Clears turn-scoped state. Work that outlived its turn deliberately
  /// survives.
  void reset() {
    _answers.clear();
    _artifacts.clear();
  }

  /// Asks for [call] to be answered in no more than [maxOutputChars].
  void start(
    ToolCall call, {
    required String responseId,
    required ToolDefinitions definitions,
    required int maxOutputChars,
    void Function(JobProgress)? onProgress,
  }) {
    if (_answers.containsKey(call.id)) return;

    final definition = definitions.definitionFor(call.name);
    if (definition == null) {
      _answers[call.id] = Future.value(
        ToolCallFailed(
          callId: call.id,
          toolName: call.name,
          message: 'Unrecognized tool "${call.name}".',
        ),
      );
      return;
    }

    final barrier = _generation[call.id] = Completer<void>();
    final identity = ToolCallIdentity(
      conversationId: _conversationId,
      agentId: _agentId,
      responseId: responseId,
      callId: call.id,
    );
    final request = ToolCallRequest(
      call,
      definition: definition,
      generationEnded: barrier.future,
      onProgress: onProgress,
      identity: identity,
      outputPath: _layout.toolOutput(identity),
      maxOutputChars: maxOutputChars,
    );
    _live[call.id] = request;
    _answers[call.id] = _answerFor(request);
    _requests.add(request);
  }

  Future<ToolCallResponse> answer(String callId) => _answers[callId]!;

  /// Awaits the answers for [order], in that order, and returns them.
  Future<List<ToolCallResponse>> join(
    List<ToolCall> order, {
    Future<void>? aborted,
  }) async {
    assert(
      order.every((call) => _answers.containsKey(call.id)),
      'join before start: every tool call must have a pending answer',
    );
    for (final call in order) {
      _generation.remove(call.id)?.complete();
    }
    final all = Future.wait([for (final call in order) _answers[call.id]!]);
    if (aborted == null) return all;
    final results = await Future.any<List<ToolCallResponse>?>([
      all,
      aborted.then((_) => null),
    ]);
    return results ?? const [];
  }

  /// Cancels calls that have not yet received a terminal response.
  void abortTurn() => _abandonAll();

  void dispose() => _abandonAll();

  void _abandonAll() {
    final live = _live.values.toList();
    _live.clear();
    for (final barrier in _generation.values) {
      barrier.complete();
    }
    _generation.clear();
    for (final request in live) {
      request.settle(
        ToolCallCanceled(
          callId: request.call.id,
          toolName: request.call.name,
          message: 'The tool call was interrupted.',
          elapsedMs: request.elapsedMs,
        ),
      );
    }
  }

  /// Stops tracking a call once its work is over. Work that handed back a
  /// background handle is not over, so it stays stoppable.
  Future<ToolCallResponse> _answerFor(ToolCallRequest request) async {
    final response = await request.response;
    if (owns(request)) _live.remove(request.call.id);
    if (request.readableBytes != null) _artifacts[request.call.id] = request;
    return response;
  }
}
