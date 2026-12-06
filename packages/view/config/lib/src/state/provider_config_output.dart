import 'package:bestie_config_view/src/state/provider_config_data.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:intentions/intentions.dart';

@model
sealed class ProviderConfigOutput {
  const ProviderConfigOutput();
}

@model
final class ProviderEditStarted extends ProviderConfigOutput {
  const ProviderEditStarted(this.text);
  final String text;
}

@model
final class ProviderConfigUpdated extends ProviderConfigOutput {
  const ProviderConfigUpdated();
}

@model
final class ProviderCommandRequested extends ProviderConfigOutput {
  const ProviderCommandRequested(this.request);
  final CommandOpenRequest request;
}

@model
final class ProviderCursorMoved extends ProviderConfigOutput {
  const ProviderCursorMoved(this.index);
  final int index;
}

@model
final class ProviderExitCompleted extends ProviderConfigOutput {
  const ProviderExitCompleted(this.destination);
  final ProviderExitDestination destination;
}
