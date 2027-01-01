import 'package:tool_protocol/src/models/tool_call_identity.dart';

/// Exact calls whose execution authority has been withdrawn.
final class ToolCallsAbandoned {
  ToolCallsAbandoned({required Set<ToolCallIdentity> calls})
    : calls = Set.unmodifiable(calls);

  final Set<ToolCallIdentity> calls;
}
