import 'package:bestie_config_view/src/state/provider_config_data.dart';
import 'package:intentions/intentions.dart';
import 'package:provider_use_case/provider_use_case.dart';

@model
sealed class ProviderConfigInput {
  const ProviderConfigInput();
}

@model
final class ProviderSnapshotChanged extends ProviderConfigInput {
  const ProviderSnapshotChanged(this.snapshot);
  final ProviderConfigSnapshot snapshot;
}

@model
final class ProviderMoveSelection extends ProviderConfigInput {
  const ProviderMoveSelection(this.delta);
  final int delta;
}

@model
final class ProviderActivate extends ProviderConfigInput {
  const ProviderActivate();
}

@model
final class ProviderBack extends ProviderConfigInput {
  const ProviderBack();
}

@model
final class ProviderLeave extends ProviderConfigInput {
  const ProviderLeave(this.destination);
  final ProviderExitDestination destination;
}

@model
final class ProviderConfirmEdit extends ProviderConfigInput {
  const ProviderConfirmEdit(this.text);
  final String text;
}

@model
final class ProviderCancelEdit extends ProviderConfigInput {
  const ProviderCancelEdit();
}

@model
final class ProviderDiscardDecision extends ProviderConfigInput {
  const ProviderDiscardDecision(this.decision);
  final ProviderDiscardDecisionKind decision;
}

@model
enum ProviderDiscardDecisionKind { save, discard, keepEditing }

@model
final class ProviderDeleteDecision extends ProviderConfigInput {
  const ProviderDeleteDecision({required this.delete});
  final bool delete;
}

@model
final class ProviderCommandRejected extends ProviderConfigInput {
  const ProviderCommandRejected(this.message);
  final String message;
}

@model
final class ProviderDraftEditRequested extends ProviderConfigInput {
  const ProviderDraftEditRequested(this.field);
  final ProviderDraftField field;
}

@model
enum ProviderDraftField { baseUrl, apiKey }
