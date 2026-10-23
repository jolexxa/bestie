import 'package:app_use_case/app_use_case.dart';
import 'package:bestie_commands_use_case/bestie_commands_use_case.dart';
import 'package:bestie_config_use_case/bestie_config_use_case.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:provider_repository/provider_repository.dart';
import 'package:sandbox_repository/sandbox_repository.dart';

@model
class StatusBarData {
  StatusBarData({
    required this.status,
    required this.credits,
    required this.sandbox,
    required this.overlay,
    required this.keyFocus,
    required this.configEditing,
    required this.commandSession,
  });

  ProviderStatus status;
  CreditsResult? credits;

  /// How far along the session's sandbox is since startup.
  SandboxReadiness sandbox;

  /// How hard the model is set to think, once the chat has said.
  String? reasoningMode;

  /// The viewed conversation's context fill, once it has one.
  ChatContextStats? stats;

  /// The overlay covering the app, if any.
  AppOverlay overlay;

  /// Where the chat screen's keys go.
  KeyFocus keyFocus;

  /// Whether an agent's ask for write access awaits the user, taking Tab.
  bool writeAccessAsked = false;

  /// The config address being typed into, if any.
  ConfigAddressBase? configEditing;

  /// Where the command session stands.
  CommandSession commandSession;

  /// Whether the primary conversation was mid-turn at the last look.
  bool turnInFlight = false;
}
