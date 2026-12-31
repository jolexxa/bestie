/// Session-scoped access to an ACP peer.
library;

import 'package:acp_dart/acp_dart.dart' as acp;
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:sandbox_repository/sandbox_repository.dart';

/// Borrows a connected peer and binds every message to the same session.
@repository
class AcpRepository {
  const AcpRepository(this._client, {required String sessionId})
    : _sessionId = sessionId;

  final acp.AppContext _client;
  final String _sessionId;

  Future<ApprovalAnswer> requestPermission(
    ApprovalRequest ask, {
    required Future<void> cancelled,
  }) async {
    try {
      final allowId = ask is CommandApproval ? 'once-${ask.id}' : 'session';
      final title = switch (ask) {
        CommandApproval() =>
          '${ask.prompt}\nRequested by ${ask.agentId}\nReason: ${ask.reason}',
        FilesystemApproval() =>
          '${ask.create ? "Create directory and " : ""}Allow agents to '
              '${ask.rights} ${ask.path}\nRequested by ${ask.agentId}\n'
              'Reason: ${ask.reason}',
      };
      final params = acp.RequestPermissionRequest(
        sessionId: _sessionId,
        toolCall: acp.ToolCallUpdate(
          toolCallId: ask.callId ?? ask.id,
          title: approvalText(title),
          status: acp.ToolCallStatus.pending,
        ),
        options: [
          acp.PermissionOption(
            optionId: allowId,
            name: switch (ask) {
              CommandApproval() => 'Allow once outside the sandbox',
              FilesystemApproval() =>
                'Allow all agents to ${ask.rights} '
                    '${approvalText(ask.path)} for this session',
            },
            kind: ask is CommandApproval
                ? acp.PermissionOptionKind.allowOnce
                : acp.PermissionOptionKind.allowAlways,
          ),
          acp.PermissionOption(
            optionId: 'deny',
            name: 'Deny this request',
            kind: acp.PermissionOptionKind.rejectOnce,
          ),
        ],
      );
      final response = await _client.request<Map<String, dynamic>>(
        'session/request_permission',
        params: params.toJson(),
        cancellation: cancelled,
        stopWaitingOnCancel: true,
      );
      return switch (acp.RequestPermissionResponse.fromJson(response).outcome) {
        acp.SelectedOutcome(:final optionId) when optionId == allowId =>
          ApprovalAnswer.allowed,
        acp.SelectedOutcome(optionId: 'deny') => ApprovalAnswer.declined,
        _ => ApprovalAnswer.unavailable,
      };
    } on Object {
      return ApprovalAnswer.unavailable;
    }
  }

  Future<void> userMessage(String text) => _notify(
    acp.UserMessageChunkSessionUpdate(
      content: acp.TextContentBlock(text: text),
    ),
  );

  Future<void> publish(TurnEvent event) {
    final update = switch (event) {
      TurnText(:final text) => acp.AgentMessageChunkSessionUpdate(
        content: acp.TextContentBlock(text: text),
      ),
      TurnCall(:final call) => acp.ToolCallSessionUpdate(
        toolCallId: call.id,
        title: call.name,
        status: acp.ToolCallStatus.inProgress,
        rawInput: call.arguments,
      ),
      TurnToolProgress(:final callId, :final update) =>
        acp.ToolCallUpdateSessionUpdate(
          toolCallId: callId,
          status: acp.ToolCallStatus.inProgress,
          title: switch (update.fraction) {
            final fraction? => '${update.label} ${(fraction * 100).floor()}%',
            null => update.label,
          },
        ),
      TurnReply(:final response) => acp.ToolCallUpdateSessionUpdate(
        toolCallId: response.callId,
        status: response is ToolCallSucceeded
            ? acp.ToolCallStatus.completed
            : acp.ToolCallStatus.failed,
        rawOutput: response.modelText,
        content: [
          acp.ContentToolCallContent(
            content: acp.TextContentBlock(text: response.modelText),
          ),
        ],
      ),
      TurnEnded() => null,
    };
    return update == null ? Future.value() : _notify(update);
  }

  Future<void> _notify(acp.SessionUpdate update) {
    return _client.notify(
      'session/update',
      acp.SessionNotification(
        sessionId: _sessionId,
        update: update,
      ).toJson(),
    );
  }

  void abort(Object error) => _client.close(error);
}
