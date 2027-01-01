import 'package:agent_runtime/agent_runtime.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:built_in_server_client/src/built_in_agent_sessions.dart';
import 'package:built_in_server_client/src/built_in_server_client.dart';
import 'package:built_in_server_client/src/built_in_server_link.dart';
import 'package:built_in_server_client/src/disconnect_wording.dart';
import 'package:completion_protocol/completion_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:provider_protocol/provider_protocol.dart';

/// A model the local server loaded for this bestie, served over the owner
/// session it was loaded on.
@PartOf(BuiltInServerClient)
final class BuiltInServerModel implements ProviderModel {
  BuiltInServerModel({
    required BuiltInServerLink link,
    required int generation,
    required CompletionClient client,
    required PromptMeasurer measurer,
    required ModelReady ready,
    required String modelId,
    required DisconnectWording wording,
  }) : _link = link,
       _generation = generation,
       contextWindow = ready.contextSize,
       maxAgents = ready.maxAgents,
       deviceBytes = ready.deviceBytes,
       runtime = CompletionAgentRuntime(
         planner: SubmissionPlanner(measurer: measurer),
         client: client,
         sessions: BuiltInAgentSessions(link: link),
         options: AgentRuntimeOptions(
           exactAdmission: true,
           supportsImages: ready.supportsImages,
           modelId: modelId,
           contextWindow: ready.contextSize,
           maxAgents: ready.maxAgents,
         ),
       ),
       lost = link.untilDetached().then(wording.failureFor);

  final BuiltInServerLink _link;
  final int _generation;

  @override
  final int contextWindow;

  @override
  final int maxAgents;

  @override
  final int deviceBytes;

  @override
  final AgentRuntime runtime;

  @override
  final Future<ProviderFailure> lost;

  /// Frees the model's memory, keeping the server, unless a newer load
  /// already took it over.
  @override
  Future<DisposeRuntimeResult> release() async {
    final result = await runtime.dispose();
    if (result is DisposeRuntimeSucceeded) await _link.unload(_generation);
    return result;
  }
}
