import 'package:process_host/process_host.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// How a process exit reads as a fact kept with the call.
extension ProcessExitStatus on ProcessExit? {
  ExitStatus get asExitStatus => switch (this) {
    ProcessExited(:final code) => ExitedWithCode(code),
    ProcessSignaled(:final signal) => KilledBySignal(signal),
    ProcessUnknown() ||
    ProcessSupervisorLost() ||
    null => const ExitUnreported(),
  };
}
