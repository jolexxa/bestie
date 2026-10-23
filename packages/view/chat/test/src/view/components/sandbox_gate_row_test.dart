import 'package:bestie_chat_view/src/view/components/sandbox_gate_row.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/legacy.dart';
import 'package:bestie_ui/testing.dart';
import 'package:nocterm/nocterm.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:test/test.dart';

Component _themed(Component child) => AppTheme(
  data: appThemeDefault,
  child: TuiTheme(data: appThemeDefault.tui, child: child),
);

const _size = Size(200, 1);

Future<void> _expectGate(
  SandboxReadiness readiness,
  String hint, {
  required Color accent,
}) => testNocterm('sandbox gate', size: _size, (tester) async {
  await tester.pumpComponent(_themed(SandboxGateRow(readiness: readiness)));

  expect(screenText(tester), startsWith('⛨ Sandbox  $hint'));
  expect(tester.terminalState.getCellAt(0, 0)?.style.color, accent);
  final title = tester.terminalState.getCellAt(2, 0)!.style;
  expect(title.color, accent);
  expect(title.fontWeight, FontWeight.bold);
  final hintCell = tester.terminalState.getCellAt(11, 0)!.style;
  expect(hintCell.color, appThemeDefault.muted);
});

void main() {
  group('SandboxGateRow', () {
    test(
      'asks for Enter before the sandbox is set up',
      () => _expectGate(
        const SandboxAwaitingInitialization(),
        'Press Enter to initialize the sandbox (one-time administrator '
        'privileges required). This can take a few minutes on Windows.',
        accent: appThemeDefault.accent.border,
      ),
    );

    test(
      'says the host is being prepared',
      () => _expectGate(
        const SandboxPreparingHost(),
        'Initializing the sandbox… this can take a few minutes on Windows.',
        accent: appThemeDefault.accent.border,
      ),
    );

    test(
      'says the sandbox is being provisioned',
      () => _expectGate(
        const SandboxProvisioning(),
        'Provisioning the sandbox…',
        accent: appThemeDefault.accent.border,
      ),
    );

    test(
      'names a failure in the error color and offers a retry',
      () => _expectGate(
        const SandboxInitializationFailed('no admin'),
        'Sandbox initialization failed: no admin. Press Enter to try again.',
        accent: appThemeDefault.error,
      ),
    );

    test('says nothing past the title once ready', () async {
      await testNocterm('sandbox gate ready', size: _size, (tester) async {
        await tester.pumpComponent(
          _themed(const SandboxGateRow(readiness: SandboxReady())),
        );
        expect(screenText(tester).trimRight(), '⛨ Sandbox');
      });
    });

    test('cuts a hint too long for its row short', () async {
      await testNocterm('sandbox gate narrow', size: const Size(40, 1), (
        tester,
      ) async {
        await tester.pumpComponent(
          _themed(
            const SandboxGateRow(readiness: SandboxAwaitingInitialization()),
          ),
        );
        final row = screenText(tester).split('\n').first;
        expect(row, startsWith('⛨ Sandbox  Press Enter'));
        expect(row, isNot(contains('Windows')));
      });
    });
  });
}
