import 'dart:async';

import 'package:asset_download_repository/asset_download_repository.dart';
import 'package:fake_async/fake_async.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:rxdart/rxdart.dart';
import 'package:speech_repository/speech_repository.dart';
import 'package:test/test.dart';
import 'package:voice_self_test_use_case/voice_self_test_use_case.dart';

class _Downloads extends Mock implements AssetDownloadRepository {}

class _Speech extends Mock implements SpeechRepository {}

void main() {
  const absent = SpeechPackState(status: SpeechPackStatus.absent);
  const active = SpeechPackState(status: SpeechPackStatus.active);
  const ready = SpeechPackState(status: SpeechPackStatus.ready);
  SpeechPackInUse access(Future<void> Function() release) => SpeechPackInUse(
    asr: '/pack/recognizer',
    tts: '/pack/synthesizer',
    voices: '/pack/voices',
    release: release,
  );
  const install = VoiceTestMode.installIfAbsent;
  late _Downloads downloads;
  late _Speech speech;
  late VoiceSelfTestUseCase useCase;

  setUp(() {
    downloads = _Downloads();
    when(
      downloads.acquireSpeechPack,
    ).thenAnswer((_) async => access(() async {}));
    speech = _Speech();
    useCase = VoiceSelfTestUseCase(downloads: downloads, speech: speech);
    when(downloads.refreshSpeechPack).thenAnswer((_) async => absent);
    when(() => downloads.speechPack).thenReturn(absent);
    when(
      () => speech.verify(any()),
    ).thenAnswer((_) async => const SpeechVerified());
  });

  void expectModelsVerified(VoiceSelfTestStep? result) {
    expect(
      result,
      isA<VoiceSelfTestPassed>().having(
        (step) => step.modelsVerified,
        'verified models',
        isTrue,
      ),
    );
    final models =
        verify(() => speech.verify(captureAny())).captured.single
            as SpeechModels;
    expect(models.asr, '/pack/recognizer');
    expect(models.tts, '/pack/synthesizer');
    expect(models.voice, p.join('/pack/voices', SpeechVoice.tilly.filename));
  }

  Matcher failed(String reason) => isA<VoiceSelfTestFailed>().having(
    (step) => step.reason,
    'failure reason',
    reason,
  );

  test('clean offline launch checks setup first and never downloads', () async {
    expect(await useCase.begin(), isA<CheckVoiceSetup>());
    verify(downloads.refreshSpeechPack).called(1);
    verifyZeroInteractions(speech);
    final result = await useCase.afterSetupCheck(VoiceTestMode.offline);
    expect(
      result,
      isA<VoiceSelfTestPassed>().having(
        (step) => step.modelsVerified,
        'verified models',
        isFalse,
      ),
    );
    verify(() => speech.verify(null)).called(1);
    verifyNever(downloads.downloadSpeechPack);
    verifyNever(() => downloads.speechPacks);
  });

  test(
    'already verified models skip setup and go straight to speech',
    () async {
      when(downloads.refreshSpeechPack).thenAnswer((_) async => ready);
      expectModelsVerified(await useCase.begin());
      verifyNever(downloads.downloadSpeechPack);
    },
  );

  test(
    'an incomplete or unavailable existing pack cannot pass offline',
    () async {
      for (final status in SpeechPackStatus.values.where(
        (s) => s != SpeechPackStatus.absent && s != SpeechPackStatus.ready,
      )) {
        when(
          downloads.refreshSpeechPack,
        ).thenAnswer((_) async => SpeechPackState(status: status));
        expect(
          await useCase.begin(),
          failed('Speech pack status: ${status.name}'),
        );
      }
      verifyNever(downloads.downloadSpeechPack);
      verifyZeroInteractions(speech);
    },
  );

  test('a setup screen that changes the pack fails in both modes', () async {
    expect(await useCase.begin(), isA<CheckVoiceSetup>());
    when(() => downloads.speechPack).thenReturn(active);
    for (final mode in VoiceTestMode.values) {
      expect(
        await useCase.afterSetupCheck(mode),
        failed('Voice setup changed the speech pack.'),
      );
    }
    verifyNever(downloads.downloadSpeechPack);
    verifyZeroInteractions(speech);
  });

  test('reports the reason when installation is refused', () async {
    when(downloads.downloadSpeechPack).thenAnswer(
      (_) async => const SpeechPackState(
        status: SpeechPackStatus.busy,
        reason: 'Another installation is running.',
      ),
    );
    expect(
      await useCase.afterSetupCheck(install),
      failed('Another installation is running.'),
    );
    verifyNever(() => downloads.speechPacks);
    verifyZeroInteractions(speech);
  });

  test(
    'an immediate installation result needs no stream subscription',
    () async {
      when(downloads.downloadSpeechPack).thenAnswer((_) async => ready);
      expectModelsVerified(await useCase.afterSetupCheck(install));
      verify(downloads.downloadSpeechPack).called(1);
      verifyNever(() => downloads.speechPacks);
    },
  );

  test(
    'a completion before subscription is recovered from the latest state',
    () async {
      final states = BehaviorSubject<SpeechPackState>.seeded(ready);
      addTearDown(states.close);
      when(downloads.downloadSpeechPack).thenAnswer((_) async => active);
      when(() => downloads.speechPacks).thenAnswer((_) => states);
      expectModelsVerified(await useCase.afterSetupCheck(install));
      expect(states.hasListener, isFalse);
    },
  );

  test('a failed diagnostic propagates the speech runtime reason', () async {
    when(() => speech.verify(any())).thenAnswer(
      (_) async => const SpeechVerificationFailed('Echo check failed.'),
    );
    expect(
      await useCase.afterSetupCheck(VoiceTestMode.offline),
      failed('Echo check failed.'),
    );
    when(downloads.refreshSpeechPack).thenAnswer((_) async => ready);
    expect(await useCase.begin(), failed('Echo check failed.'));
    verifyNever(downloads.downloadSpeechPack);
  });

  group('active installation', () {
    late BehaviorSubject<SpeechPackState> states;
    VoiceSelfTestResult? result;

    void start(FakeAsync time) {
      result = null;
      states = BehaviorSubject<SpeechPackState>.seeded(active);
      when(downloads.downloadSpeechPack).thenAnswer((_) async => active);
      when(() => downloads.speechPacks).thenAnswer((_) => states);
      unawaited(
        useCase.afterSetupCheck(install).then<void>((step) {
          result = step;
        }),
      );
      time.flushMicrotasks();
      expect(states.hasListener, isTrue);
      expect(result, isNull);
      verify(downloads.downloadSpeechPack).called(1);
      verifyZeroInteractions(speech);
    }

    void finish(FakeAsync time) {
      expect(states.hasListener, isFalse);
      expect(time.nonPeriodicTimerCount, 0);
      unawaited(states.close());
      time.flushMicrotasks();
    }

    test('waits for completion and verifies exactly once', () {
      fakeAsync((time) {
        start(time);
        states
          ..add(active)
          ..add(ready)
          ..add(ready);
        time.flushMicrotasks();
        expectModelsVerified(result);
        finish(time);
      });
    });

    test('stops at the first failure and does not verify a later retry', () {
      fakeAsync((time) {
        start(time);
        states
          ..add(
            const SpeechPackState(
              status: SpeechPackStatus.failed,
              reason: 'Checksum mismatch.',
            ),
          )
          ..add(ready);
        time.flushMicrotasks();
        expect(result, failed('Checksum mismatch.'));
        verifyZeroInteractions(speech);
        finish(time);
      });
    });

    test('progress cannot extend the deadline or retain the listener', () {
      fakeAsync((time) {
        start(time);
        for (var minute = 1; minute <= 29; minute++) {
          time.elapse(const Duration(minutes: 1));
          states.add(
            SpeechPackState(
              status: SpeechPackStatus.active,
              transferredBytes: minute,
              totalBytes: 100,
            ),
          );
          time.flushMicrotasks();
          expect(result, isNull);
        }
        time.elapse(const Duration(seconds: 59));
        expect(result, isNull);
        expect(states.hasListener, isTrue);
        time.elapse(const Duration(seconds: 1));
        expect(result, failed('Speech pack installation timed out.'));
        expect(states.hasListener, isFalse);
        states.add(ready);
        time.flushMicrotasks();
        verifyZeroInteractions(speech);
        finish(time);
      });
    });
  });

  test('diagnostics cannot run with stale model paths', () async {
    when(downloads.refreshSpeechPack).thenAnswer((_) async => ready);
    when(
      downloads.acquireSpeechPack,
    ).thenAnswer((_) async => const SpeechPackRefused('changed'));
    expect(await useCase.begin(), failed('changed'));
    verifyZeroInteractions(speech);
  });

  test(
    'diagnostics retain access until native verification finishes',
    () async {
      final pending = Completer<SpeechVerificationResult>();
      final unlocked = Completer<void>();
      when(downloads.refreshSpeechPack).thenAnswer((_) async => ready);
      when(downloads.acquireSpeechPack).thenAnswer(
        (_) async => access(() async => unlocked.complete()),
      );
      when(() => speech.verify(any())).thenAnswer((_) => pending.future);
      final diagnostic = useCase.begin();
      await pumpEventQueue();
      expect(unlocked.isCompleted, isFalse);
      pending.complete(const SpeechVerificationFailed('inference'));
      expect(await diagnostic, failed('inference'));
      expect(unlocked.isCompleted, isTrue);
    },
  );
}
