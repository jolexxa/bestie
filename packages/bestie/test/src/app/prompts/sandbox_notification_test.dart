import 'package:bestie/src/app/prompts/sandbox_notification.dart';
import 'package:rxdart/rxdart.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:test/test.dart';

void main() {
  test('publishes only distinct safe observations and source loss', () async {
    final readiness = BehaviorSubject<SandboxReadiness>.seeded(
      const SandboxPreparingHost(),
    );
    final observations = sandboxContext(readiness.stream).toList();
    readiness
      ..add(const SandboxProvisioning())
      ..add(const SandboxReady())
      ..addError(StateError('/private'))
      ..add(const SandboxReady());
    await readiness.close();
    final seen = await observations;
    expect(seen.map((update) => update.source), everyElement('sandbox'));
    expect(seen.map((update) => update.version), [1, 2, 3, 4, 5]);
    expect(seen.map((update) => update.text), [
      contains('in progress'),
      contains('ready'),
      'Sandbox status is unavailable.',
      contains('ready'),
      'Sandbox status is unavailable.',
    ]);
  });

  test(
    'closing the session detaches the source without a final update',
    () async {
      final readiness = BehaviorSubject<SandboxReadiness>.seeded(
        const SandboxDisabled(),
      );
      addTearDown(readiness.close);
      final seen = <String?>[];
      final subscription = sandboxContext(readiness.stream).listen(
        (update) => seen.add(update.text),
      );
      await pumpEventQueue();
      await subscription.cancel();
      expect(readiness.hasListener, isFalse);
      readiness.add(const SandboxReady());
      await pumpEventQueue();
      expect(seen, [contains('disabled')]);
    },
  );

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
