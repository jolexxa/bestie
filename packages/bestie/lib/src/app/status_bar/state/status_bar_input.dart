import 'package:app_use_case/app_use_case.dart';
import 'package:bestie_commands_use_case/bestie_commands_use_case.dart';
import 'package:bestie_config_use_case/bestie_config_use_case.dart';
import 'package:bestie_sandbox_use_case/bestie_sandbox_use_case.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:provider_repository/provider_repository.dart';
import 'package:sandbox_repository/sandbox_repository.dart';

@model
sealed class StatusBarInput {
  const StatusBarInput();
}

/// The session's sandbox moved along its startup.
@model
final class SandboxReadinessChanged extends StatusBarInput {
  const SandboxReadinessChanged(this.readiness);

  final SandboxReadiness readiness;
}

/// The user took back their write grants and the sandbox was rebuilt.
@model
final class WriteGrantsForgottenReported extends StatusBarInput {
  const WriteGrantsForgottenReported(this.forgotten);

  final WriteGrantsForgotten forgotten;
}

/// The provider reported a new connection status.
@model
final class ProviderStatusChanged extends StatusBarInput {
  const ProviderStatusChanged(this.status);

  final ProviderStatus status;
}

/// A balance came back from the provider.
@model
final class CreditsChanged extends StatusBarInput {
  const CreditsChanged(this.credits);

  final CreditsResult credits;
}

/// The primary conversation moved; a turn may have just finished, and the
/// viewed conversation's context fill may have changed.
@model
final class ConversationChanged extends StatusBarInput {
  const ConversationChanged(this.conversation, {required this.stats});

  final ConversationState conversation;
  final ChatContextStats? stats;
}

/// The user set how hard the model thinks, or a new model reset it.
@model
final class ReasoningModeChanged extends StatusBarInput {
  const ReasoningModeChanged(this.mode);

  final String mode;
}

/// The app reported which overlay covers it.
@model
final class OverlayVisibilityChanged extends StatusBarInput {
  const OverlayVisibilityChanged(this.overlay);

  final AppOverlay overlay;
}

/// The chat screen's keys moved.
@model
final class KeyFocusChanged extends StatusBarInput {
  const KeyFocusChanged(this.focus);

  final KeyFocus focus;
}

/// An agent's ask for write access came up or was answered.
@model
final class WriteAccessAskChanged extends StatusBarInput {
  const WriteAccessAskChanged({required this.asked});

  final bool asked;
}

/// The config overlay started or stopped typing into [address].
@model
final class ConfigEditingChanged extends StatusBarInput {
  const ConfigEditingChanged(this.address);

  final ConfigAddressBase? address;
}

/// The command session published a new snapshot.
@model
final class CommandSessionChanged extends StatusBarInput {
  const CommandSessionChanged(this.session);

  final CommandSession session;
}
