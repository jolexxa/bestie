import 'package:acp_dart/acp_dart.dart' as acp;
import 'package:bestie/src/commands/acp/acp_host.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';
import 'package:test/test.dart';

class _Sandbox extends Mock implements SandboxUseCase {}

void main() {
  for (final state in const [SandboxReady(), SandboxDisabled()]) {
    test('headless sessions can start with ${state.runtimeType}', () async {
      final sandbox = _Sandbox();
      when(() => sandbox.startup).thenAnswer((_) async => state);
      await AcpHost.checkSandbox(sandbox);
    });
  }

  for (final entry in <SandboxSettled, String>{
    const SandboxAwaitingInitialization(): 'Open Bestie interactively',
    const SandboxInitializationSkipped(): 'Open Bestie interactively',
    const SandboxInitializationFailed('permission denied'): 'permission denied',
  }.entries) {
    test('reports ${entry.key.runtimeType} without prompting', () async {
      final sandbox = _Sandbox();
      when(() => sandbox.startup).thenAnswer((_) async => entry.key);
      await expectLater(
        AcpHost.checkSandbox(sandbox),
        throwsA(
          isA<acp.RequestError>().having(
            (error) => error.message,
            'message',
            contains(entry.value),
          ),
        ),
      );
      for (final action in SandboxSetupAction.values) {
        verifyNever(() => sandbox.answerSetup(action));
      }
    });
  }
}
