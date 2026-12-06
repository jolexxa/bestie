import 'package:command_protocol/command_protocol.dart';
import 'package:provider_use_case/src/models/model_picker_launch_context.dart';
import 'package:provider_use_case/src/models/provider_config_entry.dart';

/// The palette destination for a provider row.
CommandOpenRequest providerCommandRequest(ProviderConfigEntry entry) =>
    entry.kind == ProviderEditorKind.local
    ? const CommandOpenRequest('models.installed')
    : CommandOpenRequest(
        ModelPickerLaunchContext.commandId,
        launchContext: ModelPickerLaunchContext(entry.id),
      );
