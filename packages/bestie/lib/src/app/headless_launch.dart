import 'package:intentions/intentions.dart';
import 'package:provider_protocol/provider_protocol.dart';

@model
sealed class HeadlessLaunch {
  const HeadlessLaunch();

  static HeadlessLaunch parse(List<String> args) {
    const trusted = '--allow-unsandboxed-requests';
    final flags = args.toList();
    final allow = flags.remove(trusted);
    if (flags.isEmpty) return LaunchAgent(allowUnsandboxedRequests: allow);
    final model = switch (flags) {
      ['--model', final value] => value,
      [final flag] when flag.startsWith('--model=') => flag.substring(8),
      _ => null,
    };
    if (model == null ||
        model.trim() != model ||
        ProviderModelRef.parse(model) == null) {
      return const InvalidLaunch(
        'Usage: bestie acp [--model provider:model] '
        '[--allow-unsandboxed-requests]',
      );
    }
    return LaunchAgent(model: model, allowUnsandboxedRequests: allow);
  }
}

@model
final class LaunchAgent extends HeadlessLaunch {
  const LaunchAgent({required this.allowUnsandboxedRequests, this.model});
  final bool allowUnsandboxedRequests;
  final String? model;
}

@model
final class InvalidLaunch extends HeadlessLaunch {
  const InvalidLaunch(this.message);
  final String message;
}
