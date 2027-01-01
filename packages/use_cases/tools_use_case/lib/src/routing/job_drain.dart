import 'package:tool_protocol/tool_protocol.dart';

sealed class JobDrain {
  const JobDrain();
}

final class JobsDrained extends JobDrain {
  const JobsDrained();
}

final class JobsUnresolved extends JobDrain {
  JobsUnresolved(Set<ToolCallIdentity> calls) : calls = Set.unmodifiable(calls);

  final Set<ToolCallIdentity> calls;
}
