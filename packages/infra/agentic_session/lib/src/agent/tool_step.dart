part of 'agent_session.dart';

enum _ToolFailure {
  request('Unable to save tool calls.'),
  displaced('The tool group is no longer authorized.'),
  replies('Unable to save tool replies.'),
  rejected('The runtime rejected the tool replies.');

  const _ToolFailure(this.message);
  final String message;
}

/// All calls must be sealed together. Results persist independently and
/// the runtime receives one ordered group after the join commits.
final class _ToolStep {
  _ToolStep(this.phase, this.tools, this.limit);

  final _InTurn phase;
  final PendingToolCalls tools;
  final int limit;
  Turn get attempt => phase.turn.attempt;
  bool get active => phase.submission.active;

  Future<_ToolFailure?> submit(
    List<ConversationEntry> rows,
    AgentToolsRequested request,
  ) async {
    final calls = request.toolCalls;
    final sealed = await attempt.seal(rows).settledWrite();
    if (sealed is! Committed) return _ToolFailure.request;
    await phase.owner._session.resumed;
    final definitions = phase.driver.toolDefinitions;
    final historical = [
      for (final call in calls)
        definitions.definitionFor(call.name)?.historical(call) ?? call,
    ];
    if (!active || !attempt.dispatchGroup(historical)) {
      return _ToolFailure.displaced;
    }
    for (final call in calls) {
      tools.start(
        call,
        responseId: attempt.responseId,
        definitions: definitions,
        maxOutputChars: limit,
      );
    }
    final receipts = calls.map(_acknowledge).toList();
    await tools.join(calls);
    final results = await Future.wait(receipts);
    if (!active) return null;
    if (results.any((result) => result is! Committed)) {
      return _ToolFailure.replies;
    }
    if (await attempt.join().settledWrite() is! Committed) {
      return _ToolFailure.replies;
    }
    if (!active) return null;
    return switch (await phase.driver.agent.submitToolResults(
      _replies,
      stepId: request.entry.id,
    )) {
      SubmitToolResultsRejected() => _ToolFailure.rejected,
      SubmitToolResultsAccepted() => null,
    };
  }

  Future<CommitResult> _acknowledge(ToolCall call) async {
    final response = await tools.answer(call.id);
    final artifact = tools.artifact(call.id);
    return attempt
        .acknowledge(
          response,
          artifact: artifact?.outputPath,
          readableBytes: artifact?.readableBytes,
        )
        .settledWrite();
  }

  List<ToolReply> get _replies => [
    for (final row in attempt.lastEntries.whereType<MessageEntry>())
      for (final block in row.entry.toolResponseBlocks)
        ToolReply(
          entryId: row.entry.id,
          blockId: block.id,
          response: block.response,
        ),
  ];
}
