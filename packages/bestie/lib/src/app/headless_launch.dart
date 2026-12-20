import 'package:intentions/intentions.dart';
import 'package:provider_protocol/provider_protocol.dart';

@model
sealed class HeadlessLaunch {
  const HeadlessLaunch();

  static HeadlessLaunch parse(List<String> args) {
    if (args.isEmpty) return const LaunchAgent();
    final model = switch (args) {
      ['--model', final value] => value,
      [final flag] when flag.startsWith('--model=') => flag.substring(8),
      _ => null,
    };
    if (model == null ||
        model.trim() != model ||
        ProviderModelRef.parse(model) == null) {
      return const InvalidLaunch('Usage: bestie acp [--model provider:model]');
    }
    return LaunchAgent(model);
  }
}

@model
final class LaunchAgent extends HeadlessLaunch {
  const LaunchAgent([this.model]);
  final String? model;
}

@model
final class InvalidLaunch extends HeadlessLaunch {
  const InvalidLaunch(this.message);
  final String message;
}
