import 'dart:async';
import 'dart:convert';

import 'package:agents_use_case/agents_use_case.dart';
import 'package:bestie/src/app/router/voice_call_bar.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:blocterm/blocterm.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocterm/nocterm.dart' hide isNotEmpty;
import 'package:rxdart/rxdart.dart';
import 'package:test/test.dart';

class _Agents extends Mock implements AgentsUseCase {}

class _Banners extends Mock implements BannerNotifier {}

const _listening = VoiceCallState(id: 'call', phase: VoicePhase.listening);
const _size = Size(80, 5);

void main() {
  late _Agents agents;
  late _Banners banners;
  late BehaviorSubject<VoiceCallState> calls;
  late StreamController<String> notices;

  setUpAll(
    () => registerFallbackValue(
      const BannerNotification(message: '', icon: ''),
    ),
  );

  setUp(() {
    agents = _Agents();
    banners = _Banners();
    calls = BehaviorSubject.seeded(_listening);
    notices = StreamController.broadcast();
    when(() => agents.voiceChanges).thenAnswer((_) => calls);
    when(() => agents.voiceState).thenAnswer((_) => calls.value);
    when(() => agents.voiceNotices).thenAnswer((_) => notices.stream);
    when(agents.toggleMicrophone).thenAnswer((_) async {});
    when(agents.closeVoice).thenAnswer((_) async {});
    when(agents.stopVoiceReply).thenAnswer((_) async {});
    addTearDown(calls.close);
    addTearDown(notices.close);
  });

  Component mount({Component child = const SizedBox()}) =>
      RepositoryProvider<AgentsUseCase>.value(
        value: agents,
        child: Provider<BannerNotifier>(
          value: banners,
          child: AppTheme(
            data: appThemeDefault,
            child: TuiTheme(
              data: appThemeDefault.tui,
              child: VoiceCallScope(child: child),
            ),
          ),
        ),
      );

  Future<void> refresh(NoctermTester tester) async {
    await Future<void>.delayed(Duration.zero);
    await tester.pump();
  }

  test('the live row handles clicks and lets the main view rest', () async {
    await testNocterm('call controls', size: _size, (tester) async {
      var builds = 0;
      await tester.pumpComponent(
        mount(
          child: Builder(
            builder: (context) {
              builds++;
              return const Text('Chat');
            },
          ),
        ),
      );
      await refresh(tester);
      final initial = builds;
      Future<void> tap(String label) async {
        final line = screenText(tester).split('\n').last;
        expect(line, contains(label));
        await tester.tap(line.indexOf(label), 4);
      }

      await tap('VOICE');
      verify(agents.showVoice).called(1);
      await tap('Listening');
      verify(agents.toggleMicrophone).called(1);
      calls.add(_listening.update(level: 1, partial: 'a question'));
      await refresh(tester);
      expect(screenText(tester), contains('█ Listening'));
      expect(screenText(tester), contains('a question'));
      calls.add(_listening.update(phase: VoicePhase.muted, speaking: true));
      await refresh(tester);
      expect(screenText(tester), contains('Muted'));
      expect(screenText(tester), contains('Speaking'));
      await tap('Unmute');
      await tap('Stop');
      await tap('Hang up');
      verify(agents.toggleMicrophone).called(1);
      verify(agents.stopVoiceReply).called(1);
      verify(agents.closeVoice).called(1);
      expect(builds, initial);
      await tester.pumpComponent(const SizedBox());
      expect(calls.hasListener, isFalse);
      expect(notices.hasListener, isFalse);
    });
  });

  test('raw terminal input gives only active shortcuts to the call', () async {
    await testNocterm('terminal focus', size: _size, (tester) async {
      final terminal = <String>[];
      Future<void> raw(String text) => tester.sendRawBytes(utf8.encode(text));
      await tester.pumpComponent(
        mount(
          child: InputListener(
            onInput: (bytes) {
              terminal.add(utf8.decode(bytes));
              return true;
            },
            child: const Text('Shell'),
          ),
        ),
      );
      await refresh(tester);
      await raw('\x1b[19~');
      await raw('\x1b[20~');
      await raw('\x1b[57371;1:1u');
      await raw('\x1b[57371;1:2u');
      await raw('\x1b[57371;1:3u');
      await raw('\x1b[57372u');
      verify(agents.toggleMicrophone).called(2);
      verify(agents.closeVoice).called(2);
      await raw('a');
      await raw('\x1b[19;2~');
      await raw('\x1b[18~');
      await raw('paste\x1b[19~');
      expect(terminal, ['a', '\x1b[19;2~', '\x1b[18~', 'paste\x1b[19~']);
      calls.add(const VoiceCallState());
      await refresh(tester);
      await raw('\x1b[19~');
      await raw('\x1b[20~');
      expect(terminal.skip(4), ['\x1b[19~', '\x1b[20~']);
      expect(screenText(tester), isNot(contains('Hang up')));
      await tester.pumpComponent(const SizedBox());
    });
  });

  test('an overlay cannot swallow call controls with no status bar', () async {
    await testNocterm('overlay focus', size: _size, (tester) async {
      final seen = <LogicalKey>[];
      await tester.pumpComponent(
        mount(
          child: Stack(
            children: [
              FullScreenModal(
                open: true,
                child: Focusable(
                  focused: true,
                  onKeyEvent: (event) {
                    seen.add(event.logicalKey);
                    return true;
                  },
                  child: const Text('Palette'),
                ),
              ),
            ],
          ),
        ),
      );
      await refresh(tester);
      await tester.sendKey(LogicalKey.f8);
      await tester.sendKey(LogicalKey.f9);
      verify(agents.toggleMicrophone).called(1);
      verify(agents.closeVoice).called(1);
      await tester.sendKey(LogicalKey.f7);
      await tester.sendKeyEvent(
        const KeyboardEvent(
          logicalKey: LogicalKey.f8,
          modifiers: ModifierKeys(shift: true),
        ),
      );
      expect(seen, [LogicalKey.f7, LogicalKey.f8]);
      await tester.pumpComponent(const SizedBox());
    });
  });

  test('text fallback offers the session when the device fails', () async {
    calls.add(const VoiceCallState());
    await testNocterm('text only', size: _size, (tester) async {
      await tester.pumpComponent(mount());
      await refresh(tester);
      for (final phase in [
        VoicePhase.connecting,
        VoicePhase.textOnly,
        VoicePhase.ending,
      ]) {
        calls.add(_listening.update(phase: phase));
        await refresh(tester);
        expect(screenText(tester), isNot(contains('F8')));
        await tester.sendKey(LogicalKey.f8);
        if (phase == VoicePhase.textOnly) {
          final row = screenText(tester).split('\n').last;
          expect(row, contains('Text only'));
          await tester.tap(row.indexOf('Text only'), 4);
          verify(agents.showVoice).called(1);
        }
      }
      verifyNever(agents.toggleMicrophone);
      notices.add('Voice models ready');
      await refresh(tester);
      final shown = verify(() => banners.show(captureAny())).captured;
      expect(
        (shown.single as BannerNotification).message,
        'Voice models ready',
      );
      await tester.pumpComponent(const SizedBox());
    });
  });

  for (final width in [1, 4, 7, 16, 17, 32, 34, 40, 44, 57]) {
    test('controls fit $width columns', () async {
      await testNocterm('narrow call', size: Size(width.toDouble(), 2), (
        tester,
      ) async {
        await tester.pumpComponent(mount());
        for (final phase in [VoicePhase.listening, VoicePhase.muted]) {
          calls.add(_listening.update(phase: phase, speaking: true));
          await refresh(tester);
          final line = screenText(tester).split('\n').last;
          expect(line, isNotEmpty);
          if (width >= 4) expect(line, contains('F9'));
          if (width >= 7) expect(line, contains('F8'));
          if (width >= 17) {
            expect(
              line,
              contains(phase == VoicePhase.listening ? 'Listening' : 'Muted'),
            );
          }
        }
        await tester.pumpComponent(const SizedBox());
      });
    });
  }
}
