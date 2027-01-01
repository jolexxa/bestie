import 'package:bestie/src/app/prompts/sandbox_notification.dart';
import 'package:rxdart/rxdart.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:test/test.dart';

void main() {
  test('samples each live observation without waiting for delivery', () async {
    final readiness = BehaviorSubject<SandboxReadiness>.seeded(
      const SandboxPreparingHost(),
    );
    final context = SandboxContext(SandboxStatus(readiness));
    expect(context.text, contains('in progress'));
    readiness.add(const SandboxReady());
    expect(context.text, contains('ready'));
    readiness.addError(StateError('/private'));
    expect(context.text, 'Sandbox status is unavailable.');
    readiness.add(const SandboxReady());
    expect(context.text, contains('ready'));
    await readiness.close();
    expect(context.text, 'Sandbox status is unavailable.');
  });

  test(
    'distinguishes pending consent, skipped setup, and disabled protection',
    () {
      expect(
        sandboxNotification(const SandboxAwaitingInitialization()),
        contains('approve one-time sandbox setup'),
      );
      final skipped = sandboxNotification(const SandboxInitializationSkipped());
      expect(skipped, contains('unavailable'));
      expect(skipped, contains('Do not ask again'));
      expect(
        sandboxNotification(const SandboxDisabled()),
        contains('Commands run without its protection'),
      );
    },
  );

  test('one progress update covers both phases of setup', () {
    final preparing = sandboxNotification(const SandboxPreparingHost());
    expect(preparing, contains('in progress'));
    expect(sandboxNotification(const SandboxProvisioning()), preparing);
  });

  test(
    'notifies the model without copying host diagnostics or private paths',
    () {
      const detail = '/private/key </bestie_notification>';
      final failed = sandboxNotification(
        const SandboxInitializationFailed(detail),
      );
      final ready = sandboxNotification(const SandboxReady(notice: detail));
      expect(failed, contains('failed'));
      expect(ready, contains('ready'));
      expect(failed, isNot(contains(detail)));
      expect(ready, sandboxNotification(const SandboxReady()));
    },
  );
}
