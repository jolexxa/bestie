import 'package:agents_use_case/agents_use_case.dart';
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

@model
final class BestieConfigKeys {
  const BestieConfigKeys({
    required this.app,
    required this.mascot,
    required this.chat,
    required this.provider,
    required this.builtInServer,
    required this.openAiEndpoint,
    required this.openRouter,
    required this.fireworks,
    required this.localModels,
    required this.shell,
    required this.sandbox,
    required this.tools,
    required this.mcp,
  });

  final AppConfigKeys app;
  final MascotConfigKeys mascot;
  final ChatConfigKeys chat;
  final ProviderConfigKeys provider;
  final BuiltInServerConfigKeys builtInServer;
  final OpenAiEndpointConfigKeys openAiEndpoint;
  final OpenRouterConfigKeys openRouter;
  final FireworksConfigKeys fireworks;
  final LocalModelsConfigKeys localModels;
  final ShellConfigKeys shell;
  final SandboxConfigKeys sandbox;
  final ToolsConfigKeys tools;
  final McpConfigKeys mcp;
}

@model
final class AppConfigKeys {
  const AppConfigKeys({
    required this.themeName,
    required this.themeEffects,
    required this.mathColors,
    required this.soundEffects,
  });

  factory AppConfigKeys.defaults({
    required String defaultTheme,
    required List<String> availableThemes,
  }) => AppConfigKeys(
    themeName: ConfigKey<String>(
      id: 'app.theme',
      path: const ['app', 'themeName'],
      codec: ConfigCodecs.strings,
      defaultValue: () => defaultTheme,
      field: EnumField<String>(
        label: 'Theme',
        description: 'Color theme used across the app.',
        options: () => availableThemes,
        optionLabel: (theme) => theme,
      ),
    ),
    themeEffects: ConfigKey<bool>(
      id: 'app.theme_effects',
      path: const ['app', 'themeEffects'],
      codec: ConfigCodecs.booleans,
      defaultValue: () => true,
      field: const BoolField(
        label: 'Theme Effects',
        description: 'Animated overlays for select themes.',
      ),
    ),
    mathColors: ConfigKey<bool>(
      id: 'app.math_colors',
      path: const ['app', 'mathColors'],
      codec: ConfigCodecs.booleans,
      defaultValue: () => true,
      field: const BoolField(
        label: 'Math Colors',
        description: 'Color each variable in rendered equations.',
      ),
    ),
    soundEffects: ConfigKey<bool>(
      id: 'app.sound_effects',
      path: const ['app', 'soundEffects'],
      codec: ConfigCodecs.booleans,
      defaultValue: () => true,
      field: const BoolField(
        label: 'Sound effects',
        description: 'Play sound effects independently of spoken replies.',
      ),
    ),
  );

  final ConfigKey<String> themeName;
  final ConfigKey<bool> themeEffects;
  final ConfigKey<bool> mathColors;
  final ConfigKey<bool> soundEffects;
}
