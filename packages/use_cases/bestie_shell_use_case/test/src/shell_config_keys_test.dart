import 'package:bestie_shell_use_case/bestie_shell_use_case.dart';
import 'package:config_repository/config_repository.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _MockConfig extends Mock implements ConfigKeyResolver {}

void main() {
  final inspectorHistory = ConfigKey<int>(
    id: 'tools.inspector_history',
    path: const ['tools', 'inspectorHistory'],
    codec: ConfigCodecs.integers,
    defaultValue: () => 8,
    field: const NumericField(
      label: 'Inspector History',
      description: 'Count.',
      min: 0,
      max: 64,
      step: 1,
    ),
  );

  test('the scrollback key defaults to the shipped size', () {
    final key = ShellConfigKeys.defaults(
      inspectorHistory: inspectorHistory,
    ).scrollbackMb;

    expect(key.id, 'app.shell_scrollback_mb');
    expect(key.defaultValue(), defaultShellScrollbackMb);
    expect(key.field.label, 'Shell Scrollback');
  });

  test('shares the inspector history key it was given', () {
    final keys = ShellConfigKeys.defaults(inspectorHistory: inspectorHistory);

    expect(keys.inspectorHistory, same(inspectorHistory));
  });

  test('reads the scrollback as bytes', () {
    final keys = ShellConfigKeys.defaults(inspectorHistory: inspectorHistory);
    final config = _MockConfig();
    when(() => config.resolve(keys.scrollbackMb.global)).thenReturn(3);

    expect(keys.scrollbackBytes(config), 3 << 20);
  });
}
