import 'dart:async';
import 'dart:convert';

import 'package:built_in_server_client/src/built_in_server_client.dart';
import 'package:built_in_server_client/src/models/built_in_server_connection.dart';
import 'package:built_in_server_client/src/models/server_results.dart';
import 'package:completion_protocol/completion_protocol.dart';
import 'package:dart_mappable/dart_mappable.dart';
import 'package:http/http.dart' as http;
import 'package:intentions/intentions.dart';
import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:server_lifecycle/server_lifecycle.dart';

/// The server's request-and-answer routes, each answered with a sealed
/// result instead of an exception.
@PartOf(BuiltInServerClient)
final class ServerApi {
  ServerApi({required http.Client client}) : _client = client;

  final http.Client _client;

  Future<GpuReply> controlGpu(
    BuiltInServerAttached owner,
    GpuCommand command,
  ) async {
    try {
      final response = await _client.post(
        loopbackUri(owner.port, bestieGpuPath),
        headers: _ownedJson(owner),
        body: command.toJson(),
      );
      if (response.statusCode != 200) {
        return GpuRecoveryRequired(
          id: command.id,
          message: _reasonIn(response),
        );
      }
      final reply = GpuReplyMapper.fromJson(response.body);
      final matches = switch (reply) {
        GpuReserved() => command is ReserveGpu,
        GpuReturned() => command is ReturnGpu || command is RecoverGpu,
        GpuCallRecorded(:final identity, :final released) => switch (command) {
          BindGpuCall() => !released && command.identity == identity,
          ReleaseGpuCall() => released && command.identity == identity,
          _ => false,
        },
        GpuRecoveryRequired() || GpuRefused() => true,
      };
      if (reply.id != command.id || !matches) {
        return GpuRecoveryRequired(
          id: command.id,
          message: 'Mismatched GPU acknowledgement.',
        );
      }
      return reply;
    } on Object catch (error) {
      return GpuRecoveryRequired(id: command.id, message: _describe(error));
    }
  }

  Future<ModelLoadResult> load(
    BuiltInServerAttached owner,
    ModelLoadRequest request,
  ) async {
    try {
      final response = await _client.post(
        loopbackUri(owner.port, bestieModelPath),
        headers: _ownedJson(owner),
        body: request.toJson(),
      );
      if (response.statusCode != 200) {
        return ModelLoadFailed(_reasonIn(response));
      }
      return switch (ModelStatusMapper.fromJson(response.body)) {
        final ModelReady ready when ready.identity == request.identity =>
          ModelLoaded(ready),
        ModelReady() => const ModelLoadFailed(
          'The server loaded a different model or projector.',
        ),
        final ModelStatus other => ModelLoadFailed(
          'The server answered the load with ${other.runtimeType}.',
        ),
      };
    } on Object catch (error) {
      return ModelLoadFailed(_describe(error));
    }
  }

  Future<ModelUnloadResult> unload(BuiltInServerAttached owner) async {
    try {
      final response = await _client.delete(
        loopbackUri(owner.port, bestieModelPath),
        headers: _owned(owner),
      );
      return response.statusCode == 200
          ? const ModelUnloadSucceeded()
          : ModelUnloadFailed(_reasonIn(response));
    } on Object catch (error) {
      return ModelUnloadFailed(_describe(error));
    }
  }

  Future<AgentSessionResult> openLease(
    BuiltInServerAttached owner,
    AgentIdentity agent,
  ) async {
    try {
      final response = await _client.post(
        loopbackUri(owner.port, bestieAgentPath(agent.id)),
        headers: _ownedJson(owner),
        body: AgentOpenRequest(kind: _leaseKindOf(agent.kind)).toJson(),
      );
      if (response.statusCode != 200) {
        return AgentSessionFailed(
          message: _reasonIn(response),
          uncertain: response.statusCode >= 500,
        );
      }
      return switch (AgentOpenResultMapper.fromJson(response.body)) {
        AgentOpened(:final claimedTokens) => AgentSessionOpened(
          claimedTokens: claimedTokens,
        ),
        AgentNoCapacity() => const AgentSessionNoCapacity(),
        AgentInsufficientClaim() => const AgentSessionInsufficientClaim(),
      };
    } on Object catch (error) {
      return AgentSessionFailed(message: _describe(error), uncertain: true);
    }
  }

  Future<AgentCloseOutcome> closeLease(
    BuiltInServerAttached owner,
    String agentId,
  ) async {
    try {
      final response = await _client.delete(
        loopbackUri(owner.port, bestieAgentPath(agentId)),
        headers: _owned(owner),
      );
      switch (response.statusCode) {
        case 204:
          return const AgentLeaseClosed();
        case 202:
          return const AgentClosePending();
        case 404:
          if (jsonDecode(response.body) case {
            'error': {'code': 'agent_not_found'},
          }) {
            return const AgentLeaseUnknown();
          }
      }
      return AgentCloseFailed(message: _reasonIn(response));
    } on Object catch (error) {
      return AgentCloseFailed(message: _describe(error));
    }
  }

  static AgentLeaseKind _leaseKindOf(AgentIdentityKind kind) => switch (kind) {
    AgentIdentityKind.primary => AgentLeaseKind.primary,
    AgentIdentityKind.subagent => AgentLeaseKind.subagent,
  };

  static Map<String, String> _owned(BuiltInServerAttached owner) => {
    bestieOwnerHeader: owner.ownerToken,
  };

  static Map<String, String> _ownedJson(BuiltInServerAttached owner) => {
    ..._owned(owner),
    'Content-Type': 'application/json',
  };

  /// The message of an OpenAI-style error body, else the status.
  static String _reasonIn(http.Response response) {
    try {
      final body = jsonDecode(response.body);
      if (body case {'error': {'message': final String message}}) {
        return message;
      }
    } on FormatException {
      // Not JSON; the status says enough.
    }
    return 'The local model server answered HTTP ${response.statusCode}.';
  }

  static String _describe(Object error) => switch (error) {
    http.ClientException(:final message) => message,
    MapperException(:final message) => 'Unreadable answer: $message',
    FormatException(:final message) => 'Unreadable answer: $message',
    TimeoutException() => 'The local model server did not answer in time.',
    _ => '$error',
  };
}
