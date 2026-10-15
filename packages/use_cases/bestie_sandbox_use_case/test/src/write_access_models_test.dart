import 'package:bestie_sandbox_use_case/bestie_sandbox_use_case.dart';
import 'package:bestie_sandbox_use_case/src/write_access_job.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

const _ask = WriteAccessRequest(
  id: 'a',
  path: '/home/cow/.pub-cache',
  shownPath: '~/.pub-cache',
  reason: 'dart pub get keeps packages there',
  agentId: 'primary',
);

void main() {
  group('WriteAccessRequest', () {
    test('is equal to an ask with the same every field', () {
      const same = WriteAccessRequest(
        id: 'a',
        path: '/home/cow/.pub-cache',
        shownPath: '~/.pub-cache',
        reason: 'dart pub get keeps packages there',
        agentId: 'primary',
      );

      expect(same, _ask);
      expect(same.hashCode, _ask.hashCode);
    });

    test('differs when any field does', () {
      expect(
        const WriteAccessRequest(
          id: 'a',
          path: '/home/cow/.pub-cache',
          shownPath: '~/.pub-cache',
          reason: 'dart pub get keeps packages there',
          agentId: 'subagent',
        ),
        isNot(_ask),
      );
      expect(
        const WriteAccessRequest(
          id: 'a',
          path: '/home/cow/.pub-cache',
          shownPath: '~/.pub-cache',
          reason: 'another reason',
          agentId: 'primary',
        ),
        isNot(_ask),
      );
    });
  });

  group('WriteGrantsForgotten', () {
    test('is equal when the same directories went, in order', () {
      const forgotten = WriteGrantsForgotten(directories: ['/a', '/b']);
      const same = WriteGrantsForgotten(directories: ['/a', '/b']);

      expect(same, forgotten);
      expect(same.hashCode, forgotten.hashCode);
      expect(
        const WriteGrantsForgotten(directories: ['/b', '/a']),
        isNot(forgotten),
      );
    });
  });

  group('WriteAccessJob', () {
    test('never goes to the background', () async {
      final job = WriteAccessJob(onStop: () {});
      const stillWaiting = 'still waiting';

      expect(
        await Future.any([job.inBackground, Future.value(stillWaiting)]),
        stillWaiting,
      );
      job.complete(const JobSucceeded('done'));
    });
  });
}
