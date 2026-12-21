import 'package:acp_dart/acp_dart.dart' as acp;
import 'package:bestie/src/app/acp_host.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';
import 'package:test/test.dart';

class _Sandbox extends Mock implements SandboxUseCase {}

void main() {
  test('headless sessions can start with a ready sandbox', () async {
    final sandbox = _Sandbox();
    when(() => sandbox.startup).thenAnswer((_) async => const SandboxReady());
    await AcpHost.checkSandbox(sandbox);
  });

  for (final entry in <SandboxSettled, String>{
    const SandboxAwaitingInitialization(): 'Open Bestie interactively',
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
      verifyNever(sandbox.initialize);
    });
  }
}
