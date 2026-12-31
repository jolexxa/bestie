part of 'agents_use_case.dart';

/// The app owns one slot. Its token never retains a session or device.
@model
final class VoiceCallSlot {
  Object? _owner;

  VoiceLease? acquire() {
    if (_owner != null) return null;
    final token = _owner = Object();
    return VoiceLease._(this, token);
  }
}

@model
final class VoiceLease {
  VoiceLease._(this._slot, this._token);
  final VoiceCallSlot _slot;
  final Object _token;

  void release() {
    if (identical(_slot._owner, _token)) _slot._owner = null;
  }
}

@PartOf(AgentsUseCase)
sealed class VoiceSupport {
  const VoiceSupport();

  const factory VoiceSupport.headless() = _Headless;
  const factory VoiceSupport.interactive({
    required SpeechRepository speech,
    required AssetDownloadRepository downloads,
    required VoiceCallSlot slot,
    required String prompt,
    required ToolDefinitions tools,
  }) = _InteractiveVoice;

  VoiceCallCoordinator? attach(
    AgentRepository agents,
    ProviderRepository providers,
    VoiceSelection selection,
  );
}

@PartOf(AgentsUseCase)
final class _Headless extends VoiceSupport {
  const _Headless();
  @override
  VoiceCallCoordinator? attach(
    AgentRepository agents,
    ProviderRepository providers,
    VoiceSelection selection,
  ) => null;
}

@PartOf(AgentsUseCase)
final class _InteractiveVoice extends VoiceSupport {
  const _InteractiveVoice({
    required this.speech,
    required this.downloads,
    required this.slot,
    required this.prompt,
    required this.tools,
  });
  final SpeechRepository speech;
  final AssetDownloadRepository downloads;
  final VoiceCallSlot slot;
  final String prompt;
  final ToolDefinitions tools;

  @override
  VoiceCallCoordinator attach(
    AgentRepository agents,
    ProviderRepository providers,
    VoiceSelection selection,
  ) => VoiceCallCoordinator._(agents, providers, this, selection);
}

@model
sealed class VoiceNavigation {
  const VoiceNavigation(this.id);
  final AgentSessionId id;
}

@model
final class ShowVoice extends VoiceNavigation {
  const ShowVoice(super.id);
}

@model
final class VoiceEnding extends VoiceNavigation {
  const VoiceEnding(super.id);
}

@model
enum VoiceMode { audio, text }

@model
sealed class VoiceOpenResult {
  const VoiceOpenResult();
}

@model
final class VoiceOpened extends VoiceOpenResult {
  const VoiceOpened();
}

@model
final class VoiceSetupRequired extends VoiceOpenResult {
  const VoiceSetupRequired();
}

@model
final class VoiceBusy extends VoiceOpenResult {
  const VoiceBusy();
}

@model
final class VoiceRejected extends VoiceOpenResult {
  const VoiceRejected(this.reason);
  final String reason;
}
