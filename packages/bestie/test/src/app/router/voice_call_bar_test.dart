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
const _talk = VoiceCallState(
  id: 'call',
  phase: VoicePhase.muted,
  handsFree: false,
);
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

  String bar(NoctermTester tester) => screenText(tester).split('\n').last;

  test(
    'preparing the call and loading models are visible and cancellable',
    () async {
      calls.add(const VoiceCallState(phase: VoicePhase.connecting));
      await testNocterm('opening audio', size: _size, (tester) async {
        await tester.pumpComponent(mount());
        await refresh(tester);
        expect(bar(tester), contains('Starting call…'));
        expect(bar(tester), isNot(contains('F8')));
        calls.add(_listening.update(phase: VoicePhase.connecting));
        await refresh(tester);
        final loading = bar(tester);
        expect(loading, contains('Loading voice models…'));
        expect(loading, contains('[F9 Hang up]'));
        expect(loading, isNot(contains('Listening')));
        await tester.tap(loading.indexOf('Hang up'), 4);
        verify(agents.closeVoice).called(1);
        calls.add(const VoiceCallState());
        await refresh(tester);
        expect(screenText(tester), isNot(contains('Loading')));
        await tester.pumpComponent(const SizedBox());
      });
    },
  );

  test('the live meter shows quiet speech and clears when muted', () async {
    await testNocterm('mic level history', size: _size, (tester) async {
      await tester.pumpComponent(mount());
      await refresh(tester);
      expect(bar(tester), contains('[•• Listening  F8 Mute]'));
      calls.add(
        const VoiceCallState(
          phase: VoicePhase.listening,
          previousLevel: 0.005,
          level: 0.02,
        ),
      );
      await refresh(tester);
      expect(bar(tester), contains('[▄▅ Listening'));
      calls.add(
        const VoiceCallState(
          phase: VoicePhase.listening,
          previousLevel: 0.02,
          level: 1,
        ),
      );
      await refresh(tester);
      expect(bar(tester), contains('[▅█ Listening'));
      calls.add(_listening.update(level: double.nan));
      await refresh(tester);
      expect(bar(tester), contains('[•• Listening'));
      calls.add(_listening.update(phase: VoicePhase.muted, level: 1));
      await refresh(tester);
      expect(bar(tester), contains('[⊘ Muted  F8 Unmute]'));
      expect(bar(tester), isNot(contains('█')));
      await tester.pumpComponent(const SizedBox());
    });
  });

  test('the compact meter keeps the latest sample', () async {
    await testNocterm('compact meter', size: const Size(17, 2), (tester) async {
      calls.add(
        const VoiceCallState(
          phase: VoicePhase.listening,
          previousLevel: 0.005,
          level: 1,
        ),
      );
      await tester.pumpComponent(mount());
      await refresh(tester);
      expect(bar(tester), '█ Listening F8 F9');
      await tester.pumpComponent(const SizedBox());
    });
  });

  test(
    'the status and F8 action are one visible button with hover feedback',
    () async {
      calls.add(_talk);
      await testNocterm('Talk button', size: _size, (tester) async {
        await tester.pumpComponent(mount());
        await refresh(tester);
        final row = bar(tester);
        expect(row, contains('[⊘ Muted  F8 Talk]'));
        expect(row, contains('Tap once. Mutes after you speak.'));
        final muted = row.indexOf('Muted');
        final action = row.indexOf('F8 Talk');
        final role = appThemeDefault.warning;
        TextStyle style(int x) => tester.terminalState.getCellAt(x, 4)!.style;
        expect(style(muted).backgroundColor, role.subtle);
        expect(style(action).backgroundColor, role.subtle);
        await tester.hover(muted, 4);
        await tester.pump();
        expect(style(action).backgroundColor, role.solid);
        expect(style(action).color, role.onSolid);
        expect(bar(tester), row);
        await tester.tap(muted, 4);
        verify(agents.toggleMicrophone).called(1);
        calls.add(_talk.update(phase: VoicePhase.listening));
        await refresh(tester);
        expect(bar(tester), contains('F8 Mute]'));
        expect(bar(tester), contains('Mutes when you finish speaking.'));
        calls.add(_talk.update(phase: VoicePhase.listening, partial: 'can we'));
        await refresh(tester);
        expect(bar(tester), contains('can we'));
        expect(bar(tester), isNot(contains('Mutes when')));
        calls.add(_talk);
        await refresh(tester);
        await tester.tap(action, 4);
        verify(agents.toggleMicrophone).called(1);
        await tester.pumpComponent(const SizedBox());
      });
    },
  );

  test('Talk mode gives context and leaves room for device errors', () async {
    calls.add(_talk);
    await testNocterm('wide call', size: const Size(120, 2), (tester) async {
      await tester.pumpComponent(mount());
      await refresh(tester);
      expect(bar(tester), contains('Echo cancellation is off.'));
      calls.add(_talk.update(message: 'Microphone did not respond.'));
      await refresh(tester);
      expect(bar(tester), contains('Microphone did not respond.'));
      expect(bar(tester), isNot(contains('Tap once')));
      await tester.pumpComponent(const SizedBox());
    });
  });

  test('a narrow terminal keeps the Talk hint and click target', () async {
    calls.add(_talk);
    await testNocterm('narrow Talk', size: const Size(32, 2), (tester) async {
      await tester.pumpComponent(mount());
      await refresh(tester);
      expect(bar(tester), '[⊘ Muted  F8 Talk] Tap once [F9]');
      await tester.tap(0, 1);
      verify(agents.toggleMicrophone).called(1);
      calls.add(_listening.update(speaking: true));
      await refresh(tester);
      expect(bar(tester), contains('[• Listening F8]'));
      expect(bar(tester), endsWith('[Stop] [F9]'));
      expect(bar(tester), isNot(contains('...')));
      await tester.pumpComponent(const SizedBox());
    });
  });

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
        final line = bar(tester);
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
      expect(bar(tester), contains('Speaking'));
      expect(bar(tester), contains('[Stop] [F9 Hang up]'));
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
