import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';

part 'turn_options.mapper.dart';

/// What a session's turns run under: the prompt and the per-turn sampling and
/// reasoning choices. Remembered from the last user turn so internally
/// started turns (report delivery, on-demand compaction) run the same way.
@model
@MappableClass(
  generateMethods: GenerateMethods.equals | GenerateMethods.stringify,
)
final class TurnOptions with TurnOptionsMappable {
  const TurnOptions({
    required this.systemPrompt,
    required this.sampling,
    required this.reasoningMode,
    required this.compactionReasoningMode,
  });

  /// The options an agent is minted with before any user turn has run.
  const TurnOptions.baseline(String systemPrompt)
    : this(
        systemPrompt: systemPrompt,
        sampling: const SamplingOptions(seed: 0),
        reasoningMode: 'auto',
        compactionReasoningMode: 'auto',
      );

  final String systemPrompt;
  final SamplingOptions sampling;
  final String reasoningMode;
  final String compactionReasoningMode;

  AgentConfig toAgentConfig({
    required double compactionRatio,
    required List<ToolDefinition> tools,
  }) => AgentConfig(
    systemPrompt: systemPrompt,
    sampling: sampling,
    reasoningMode: reasoningMode,
    compactionReasoningMode: compactionReasoningMode,
    compactionRatio: compactionRatio,
    tools: tools,
  );
}
