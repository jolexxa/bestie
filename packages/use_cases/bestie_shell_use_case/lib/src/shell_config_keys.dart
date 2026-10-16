import 'package:config_repository/config_repository.dart';
import 'package:intentions/intentions.dart';

const defaultShellScrollbackMb = 32;

@model
final class ShellConfigKeys {
  const ShellConfigKeys({
    required this.scrollbackMb,
    required this.inspectorHistory,
  });

  /// The shipped keys, sharing [inspectorHistory] with the tools that own
  /// it.
  factory ShellConfigKeys.defaults({
    required ConfigKey<int> inspectorHistory,
  }) => ShellConfigKeys(
    scrollbackMb: ConfigKey<int>(
      id: 'app.shell_scrollback_mb',
      path: const ['app', 'shellScrollbackMb'],
      codec: ConfigCodecs.integers,
      defaultValue: () => defaultShellScrollbackMb,
      field: const NumericField(
        label: 'Shell Scrollback',
        description: 'Megabytes of terminal history each shell keeps.',
        min: 1,
        max: 1024,
        step: 1,
      ),
    ),
    inspectorHistory: inspectorHistory,
  );

  /// History every shell keeps.
  final ConfigKey<int> scrollbackMb;

  /// How many finished agent shells stay warm for the inspector.
  final ConfigKey<int> inspectorHistory;
}

extension ShellConfigValues on ShellConfigKeys {
  /// The history every shell keeps, in bytes, as [config] has it.
  int scrollbackBytes(ConfigKeyResolver config) =>
      config.resolve(scrollbackMb.global) << 20;
}
