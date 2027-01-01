import 'package:intentions/intentions.dart';
import 'package:tool_protocol/tool_protocol.dart';

@model
sealed class JobDrain {
  const JobDrain();
}

@model
final class JobsDrained extends JobDrain {
  const JobsDrained();
}

@model
final class JobsUnresolved extends JobDrain {
  JobsUnresolved(Set<ToolCallIdentity> calls) : calls = Set.unmodifiable(calls);

  final Set<ToolCallIdentity> calls;
}
