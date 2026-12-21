import 'package:agents_use_case/agents_use_case.dart';
import 'package:bestie_config_view/src/schema/bestie_config_keys.dart';
import 'package:bestie_config_view/src/schema/config_layout.dart';
import 'package:built_in_server_use_case/built_in_server_use_case.dart';
import 'package:config_protocol/config_protocol.dart';
import 'package:fireworks_use_case/fireworks_use_case.dart';
import 'package:intentions/intentions.dart';
import 'package:local_models_use_case/local_models_use_case.dart';
import 'package:mascot_use_case/mascot_use_case.dart';
import 'package:mcp_use_case/mcp_use_case.dart';
import 'package:openai_endpoint_use_case/openai_endpoint_use_case.dart';
import 'package:openrouter_use_case/openrouter_use_case.dart';
import 'package:provider_use_case/provider_use_case.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';
import 'package:shell_use_case/shell_use_case.dart';
import 'package:tools_use_case/tools_use_case.dart';

/// The typed key handle and the overlay layout built from it.
@model
final class ConfigSchema {
  const ConfigSchema({required this.keys, required this.layout});

  final BestieConfigKeys keys;
  final ConfigLayout layout;
}

/// Assembles every feature's keys into the typed key handle and composes the
/// overlay layout.
ConfigSchema buildConfigSchema({
  required String defaultSystemPrompt,
  required String defaultTheme,
  required List<String> availableThemes,
  bool hasEnvironmentToken = false,
}) {
  final tools = ToolsConfigKeys.defaults();
  final keys = BestieConfigKeys(
    app: AppConfigKeys.defaults(
      defaultTheme: defaultTheme,
      availableThemes: availableThemes,
    ),
    mascot: MascotConfigKeys.defaults(),
    chat: ChatConfigKeys.defaults(defaultSystemPrompt: defaultSystemPrompt),
    provider: ProviderConfigKeys.defaults(),
    builtInServer: BuiltInServerConfigKeys.defaults(),
    openAiEndpoint: OpenAiEndpointConfigKeys.defaults(),
    openRouter: OpenRouterConfigKeys.defaults(),
    fireworks: FireworksConfigKeys.defaults(),
    localModels: LocalModelsConfigKeys.defaults(
      hasEnvironmentToken: hasEnvironmentToken,
    ),
    shell: ShellConfigKeys.defaults(inspectorHistory: tools.inspectorHistory),
    sandbox: SandboxConfigKeys.defaults(),
    tools: tools,
    mcp: McpConfigKeys(),
  );

  return ConfigSchema(keys: keys, layout: buildConfigLayout(keys));
}
