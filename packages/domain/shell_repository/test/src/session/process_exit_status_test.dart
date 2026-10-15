import 'package:shell_repository/shell_repository.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

void main() {
  group('ProcessExitStatus', () {
    test('a normal exit keeps its code', () {
      expect(const ProcessExited(3).asExitStatus, const ExitedWithCode(3));
    });

    test('a signaled exit keeps its signal', () {
      expect(const ProcessSignaled(9).asExitStatus, const KilledBySignal(9));
    });

    test('an exit the shell could not report reads as unreported', () {
      const ProcessExit? none = null;

      expect(const ProcessUnknown().asExitStatus, const ExitUnreported());
      expect(
        const ProcessSupervisorLost().asExitStatus,
        const ExitUnreported(),
      );
      expect(none.asExitStatus, const ExitUnreported());
    });
  });
}
