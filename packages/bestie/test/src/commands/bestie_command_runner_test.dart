import 'dart:async';

import 'package:args/command_runner.dart';
import 'package:bestie/src/commands/bestie_command_runner.dart';
import 'package:bestie/src/commands/command_host.dart';
import 'package:built_in_server_repository/built_in_server_repository.dart';
import 'package:io/io.dart';
import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sandbox_windows/sandbox_windows.dart'
    show grantSandboxAncestorsFlag;
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:voice_self_test_use_case/voice_self_test_use_case.dart';

class _Host extends Mock implements CommandHost {}

void main() {
  const trusted = '--allow-unsandboxed-requests';
  const voice = 'voice-self-test';
  const install = '--install-test-pack';
  late _Host host;
  late StringBuffer output;
  late StringBuffer errors;
  late BestieCommandRunner runner;

  BestieCommandRunner create({bool windows = false}) => BestieCommandRunner(
    host,
    isWindows: windows,
    output: output,
    errors: errors,
  );

  setUp(() {
    host = _Host();
    output = StringBuffer();
    errors = StringBuffer();
    runner = create();
  });

  test('GPU recovery identifies work before accepting confirmation', () async {
    const hold = GpuHold(
      token: 'abc',
      identity: ToolCallIdentity(
        conversationId: 'session-4',
        agentId: 'worker-2',
        responseId: 'r1',
        callId: 'c3',
      ),
    );
    when(
      () => host.recoverGpu(null),
    ).thenAnswer((_) async => const GpuVerificationNeeded(hold));
    expect(await runner.run(['gpu', 'recover']), 0);
    expect(output.toString(), contains('session-4'));
    expect(output.toString(), contains('worker-2'));
    expect(output.toString(), contains('r1'));
    expect(output.toString(), contains('c3'));
    expect(output.toString(), contains('bestie gpu recover --confirm abc'));
    when(
      () => host.recoverGpu('abc'),
    ).thenAnswer((_) async => const GpuRecoveryComplete('released'));
    expect(await runner.run(['gpu', 'recover', '--confirm', 'abc']), 0);
    expect(output.toString(), contains('released'));
    when(
      () => host.recoverGpu('stale'),
    ).thenAnswer((_) async => const GpuRecoveryFailed('changed'));
    expect(
      await runner.run(['gpu', 'recover', '--confirm', 'stale']),
      ExitCode.software.code,
    );
    expect(errors.toString(), contains('changed'));
  });

  test('no arguments and explicit chat both open interactive chat', () async {
    when(host.chat).thenAnswer((_) async {});
    expect(await runner.run([]), 0);
    expect(await runner.run(['chat']), 0);
    verify(host.chat).called(2);
  });

  test(
    'generated help documents each public mode without starting it',
    () async {
      final text = StringBuffer();
      runner = create(windows: true);
      await runZoned(
        () async {
          await runner.run(['--help']);
          await runner.run(['help', 'acp']);
          await runner.run([voice, '--help']);
        },
        zoneSpecification: ZoneSpecification(
          print: (_, _, _, line) => text.writeln(line),
        ),
      );
      expect(text.toString(), contains('chat'));
      expect(text.toString(), contains(trusted));
      expect(text.toString(), contains(install));
      expect(text.toString(), isNot(contains(grantSandboxAncestorsFlag)));
      verifyZeroInteractions(host);
    },
  );

  test(
    'invalid options and cross-command permissions fail before startup',
    () async {
      for (final args in [
        ['unknown'],
        ['unknown', 'acp'],
        ['--', voice],
        [install],
        [trusted],
        ['--model=local:x'],
        ['chat', 'extra'],
        [voice, install, install],
        [voice, '--install-test-pack=true'],
        [voice, '--no-install-test-pack'],
        [voice, trusted],
        [voice, 'acp'],
        [voice, '--'],
        ['acp', install],
        ['acp', '--voice-self-test'],
        ['acp', '--model'],
        ['acp', '--model='],
        ['acp', '--model', 'qwen'],
        ['acp', '--model', 'local:'],
        ['acp', '--model', ' local:qwen'],
        ['acp', '--model=local:qwen '],
        ['acp', '--model', '--other=local:qwen'],
        ['acp', '--model=--other:local'],
        ['acp', '--model', 'local:a', '--model', 'local:b'],
        ['acp', '--model=local:a', '--model', 'local:a'],
        ['acp', '--other'],
        ['acp', 'extra'],
        ['acp', trusted, trusted],
        ['acp', '--no-allow-unsandboxed-requests'],
        ['acp', '$trusted=true'],
        ['acp', trusted, '--'],
      ]) {
        await expectLater(
          runner.run(args),
          throwsA(isA<UsageException>()),
          reason: '$args',
        );
      }
      verifyZeroInteractions(host);
    },
  );

  test(
    'each ACP override is independent and permission defaults off',
    () async {
      when(
        () => host.acp(
          model: any(named: 'model'),
          allowUnsandboxedRequests: any(named: 'allowUnsandboxedRequests'),
        ),
      ).thenAnswer((_) async {
        Zone.current.print('diagnostic');
      });
      expect(await runner.run(['acp']), 0);
      verify(
        () => host.acp(model: null, allowUnsandboxedRequests: false),
      ).called(1);
      expect(output.toString(), isEmpty);
      expect(errors.toString(), 'diagnostic\n');
      await runner.run(['acp', '--model', 'local:qwen']);
      verify(
        () => host.acp(model: 'local:qwen', allowUnsandboxedRequests: false),
      ).called(1);
      await runner.run(['acp', trusted]);
      verify(
        () => host.acp(model: null, allowUnsandboxedRequests: true),
      ).called(1);
      for (final args in [
        ['acp', trusted, '--model=custom:org/model:tag'],
        ['acp', '--model', 'custom:org/model:tag', trusted],
      ]) {
        await runner.run(args);
        verify(
          () => host.acp(
            model: 'custom:org/model:tag',
            allowUnsandboxedRequests: true,
          ),
        ).called(1);
      }
    },
  );

  test('ACP startup failures stay off protocol stdout', () async {
    when(
      () => host.acp(model: null, allowUnsandboxedRequests: false),
    ).thenThrow(StateError('gone'));
    expect(await runner.run(['acp']), ExitCode.software.code);
    expect(output.toString(), isEmpty);
    expect(errors.toString(), contains('ACP failed'));
  });

  test(
    'both spellings preserve explicit consent and the archive report',
    () async {
      when(() => host.verifyVoice(VoiceTestMode.offline)).thenAnswer(
        (_) async => const VoiceSelfTestPassed(modelsVerified: false),
      );
      when(() => host.verifyVoice(VoiceTestMode.installIfAbsent)).thenAnswer(
        (_) async => const VoiceSelfTestPassed(modelsVerified: true),
      );
      for (final spelling in [voice, '--voice-self-test']) {
        output.clear();
        expect(await runner.run([spelling]), 0);
        expect(await runner.run([spelling, install]), 0);
        expect(
          output.toString(),
          'Voice self-test passed (models: false)\n'
          'Voice self-test passed (models: true)\n',
        );
      }
      expect(errors.toString(), isEmpty);
    },
  );

  test('a failed voice check returns a software error and a reason', () async {
    when(
      () => host.verifyVoice(VoiceTestMode.offline),
    ).thenAnswer((_) async => const VoiceSelfTestFailed('no adapter'));
    expect(await runner.run([voice]), ExitCode.software.code);
    expect(errors.toString(), 'Voice self-test failed: no adapter\n');
    expect(output.toString(), isEmpty);
  });

  test(
    'only Windows forwards the complete helper payload for verification',
    () async {
      const payload = ['add', r'C:\Shared files', '--', '--model=x', install];
      final args = [grantSandboxAncestorsFlag, ...payload];
      await expectLater(runner.run(args), throwsA(isA<UsageException>()));
      runner = create(windows: true);
      await expectLater(
        runner.run(['acp', ...args]),
        throwsA(isA<UsageException>()),
      );
      verifyZeroInteractions(host);
      when(() => host.grantAncestors(payload)).thenReturn(2);
      expect(await runner.run(args), 2);
      verify(() => host.grantAncestors(payload)).called(1);
    },
  );
}
