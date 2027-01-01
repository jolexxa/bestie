import 'package:sandbox_use_case/sandbox_use_case.dart';
import 'package:sandbox_use_case/src/filesystem_access_job.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

const _ask = FilesystemApproval(
  id: 'a',
  path: '/home/cow/.pub-cache',
  shownPath: '~/.pub-cache',
  reason: 'dart pub get keeps packages there',
  identity: ToolCallIdentity(
    conversationId: 'session',
    agentId: 'primary',
    responseId: 'response',
    callId: 'a',
  ),
);

void main() {
  group('ApprovalRequest', () {
    test('is equal to an ask with the same every field', () {
      const same = FilesystemApproval(
        id: 'a',
        path: '/home/cow/.pub-cache',
        shownPath: '~/.pub-cache',
        reason: 'dart pub get keeps packages there',
        identity: ToolCallIdentity(
          conversationId: 'session',
          agentId: 'primary',
          responseId: 'response',
          callId: 'a',
        ),
      );

      expect(same, _ask);
      expect(same.hashCode, _ask.hashCode);
    });

    test('differs when any field does', () {
      expect(
        const FilesystemApproval(
          id: 'a',
          path: '/home/cow/.pub-cache',
          shownPath: '~/.pub-cache',
          reason: 'dart pub get keeps packages there',
          identity: ToolCallIdentity(
            conversationId: 'session',
            agentId: 'subagent',
            responseId: 'response',
            callId: 'a',
          ),
        ),
        isNot(_ask),
      );
      expect(
        const FilesystemApproval(
          id: 'a',
          path: '/home/cow/.pub-cache',
          shownPath: '~/.pub-cache',
          reason: 'another reason',
          identity: ToolCallIdentity(
            conversationId: 'session',
            agentId: 'primary',
            responseId: 'response',
            callId: 'a',
          ),
        ),
        isNot(_ask),
      );
    });
  });

  group('GrantsForgotten', () {
    test('is equal when the same directories went, in order', () {
      const forgotten = GrantsForgotten(paths: ['/a', '/b']);
      const same = GrantsForgotten(paths: ['/a', '/b']);

      expect(same, forgotten);
      expect(same.hashCode, forgotten.hashCode);
      expect(
        const GrantsForgotten(paths: ['/b', '/a']),
        isNot(forgotten),
      );
    });
  });

  group('FilesystemAccessJob', () {
    test('never goes to the background', () async {
      final approvals = ApprovalRepository();
      addTearDown(approvals.dispose);
      final job = FilesystemAccessJob(approvals, approvals.nextId());
      const stillWaiting = 'still waiting';

      expect(
        await Future.any([job.inBackground, Future.value(stillWaiting)]),
        stillWaiting,
      );
      job.complete(const JobSucceeded('done'));
    });
  });
}
