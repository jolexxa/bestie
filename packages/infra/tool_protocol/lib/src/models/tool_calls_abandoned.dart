/// Calls an agent cut from its history, whose work is no longer wanted.
final class ToolCallsAbandoned {
  const ToolCallsAbandoned({
    required this.conversationId,
    required this.agentId,
    required this.callIds,
  });

  final String conversationId;
  final String agentId;
  final List<String> callIds;
}
