import 'dart:async';

import 'package:agents_use_case/agents_use_case.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:blocterm/blocterm.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// Keeps global call actions outside the focused editor and any overlays.
@view
class VoiceCallScope extends StatefulComponent {
  const VoiceCallScope({required this.child, super.key});

  final Component child;

  @override
  State<VoiceCallScope> createState() => _VoiceCallScopeState();
}

class _VoiceCallScopeState extends State<VoiceCallScope> {
  late final AgentsUseCase _agents;
  late final StreamSubscription<bool> _visibility;
  late final StreamSubscription<String> _notices;

  @override
  void initState() {
    super.initState();
    _agents = RepositoryProvider.of<AgentsUseCase>(context);
    final active = _agents.voiceChanges.map((state) => state.active);
    _visibility = active.distinct().listen((_) {
      if (mounted) setState(() {});
    });
    _notices = _agents.voiceNotices.listen((message) {
      if (!mounted) return;
      BannerNotifier.of(context).show(
        BannerNotification(
          message: message,
          icon: '◉',
          style: BannerStyle.info,
          duration: const Duration(seconds: 5),
        ),
      );
    });
  }

  @override
  void dispose() {
    unawaited(_visibility.cancel());
    unawaited(_notices.cancel());
    super.dispose();
  }

  // A focused shell consumes raw stdin before the ordinary key parser.
  // Match only standalone unmodified xterm and kitty F8/F9 sequences.
  static final _shortcut = RegExp(
    r'^\x1b\[(?:(19|20)(?:;1(?::([123]))?)?~|(57371|57372)(?:;1(?::([123]))?)?u)$',
  );

  bool _rawKey(List<int> bytes) {
    if (bytes.length < 5 || bytes.length > 12 || bytes.first != 0x1b) {
      return false;
    }
    final match = _shortcut.firstMatch(String.fromCharCodes(bytes));
    if (match == null) return false;
    final key = switch (match[1] ?? match[3]) {
      '19' || '57371' => LogicalKey.f8,
      _ => LogicalKey.f9,
    };
    final event = match[2] ?? match[4];
    return _activate(key, pressed: event == null || event == '1');
  }

  bool _activate(LogicalKey key, {bool pressed = true}) {
    final call = _agents.voiceState;
    if (key == LogicalKey.f8 && call.canMute) {
      if (pressed) unawaited(_agents.toggleMicrophone());
      return true;
    }
    if (key == LogicalKey.f9 && call.active) {
      if (pressed) unawaited(_agents.closeVoice());
      return true;
    }
    return false;
  }

  @override
  Component build(BuildContext context) {
    final active = _agents.voiceState.active;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Raw and parsed input visit siblings in tree order. Keep this slot
        // stable so opening a call preserves the editor and terminal.
        InputListener(
          onInput: (bytes) => active && _rawKey(bytes),
          child: Focusable(
            focused: active,
            onKeyEvent: (event) =>
                !event.modifiers.hasAnyModifier && _activate(event.logicalKey),
            child: const SizedBox.shrink(),
          ),
        ),
        Expanded(child: component.child),
        if (active) const VoiceCallBar(),
      ],
    );
  }
}

enum _Control { name, status, microphone, stop, hangUp }

/// The meter has its own subscription so level changes only redraw this row.
@view
class VoiceCallBar extends StatefulComponent {
  const VoiceCallBar({super.key});

  @override
  State<VoiceCallBar> createState() => _VoiceCallBarState();
}

class _VoiceCallBarState extends State<VoiceCallBar> {
  late final AgentsUseCase _agents;
  late final StreamSubscription<VoiceCallState> _subscription;

  @override
  void initState() {
    super.initState();
    _agents = RepositoryProvider.of<AgentsUseCase>(context);
    _subscription = _agents.voiceChanges.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    unawaited(_subscription.cancel());
    super.dispose();
  }

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    final call = _agents.voiceState;
    final status = switch (call.phase) {
      VoicePhase.idle => '',
      VoicePhase.connecting => 'Connecting…',
      VoicePhase.textOnly => 'Text only',
      VoicePhase.ending => 'Ending…',
      VoicePhase.muted => '⊘ Muted',
      VoicePhase.listening => '${_meter(call.level)} Listening',
    };
    final action = call.muted ? (call.handsFree ? 'Unmute' : 'Talk') : 'Mute';
    final detail = call.message ?? (call.speaking ? 'Speaking' : call.partial);
    return Container(
      height: 1,
      color: theme.surfaceRaised,
      child: LayoutBuilder(
        builder: (context, constraints) {
          const name = ' ◉ VOICE  ';
          const stop = ' Stop ';
          const hangUp = ' F9 Hang up ';
          final microphone = '  F8 $action';
          final labels = {
            _Control.name: name,
            _Control.status: status,
            if (call.canMute) _Control.microphone: microphone,
            if (call.speaking) _Control.stop: stop,
            _Control.hangUp: hangUp,
          };
          final layout = DropOrder<_Control>(
            parts: [
              for (final entry in labels.entries)
                DropPart(
                  entry.key,
                  ideal: UnicodeWidth.stringWidth(entry.value),
                ),
            ],
            steps: const [
              DropStep.remove(_Control.name),
              DropStep.shrink(_Control.microphone, to: 3),
              DropStep.shrink(_Control.hangUp, to: 3),
              DropStep.remove(_Control.stop),
              DropStep.shrink(_Control.status, to: 1),
              DropStep.remove(_Control.microphone),
              DropStep.remove(_Control.hangUp),
              DropStep.remove(_Control.status),
            ],
          ).fit(constraints.maxWidth.toInt());

          Component button(
            _Control key,
            Color color,
            VoidCallback tap, {
            String? compact,
          }) {
            final width = layout.extentOf(key);
            if (width == null) return const SizedBox.shrink();
            final label = labels[key]!;
            final short =
                compact != null && width < UnicodeWidth.stringWidth(label);
            return GestureDetector(
              onTap: tap,
              child: Text(
                short ? compact : label,
                style: TextStyle(color: color),
                maxLines: 1,
              ),
            );
          }

          return Row(
            children: [
              button(_Control.name, theme.special.text, _agents.showVoice),
              button(
                _Control.status,
                call.canMute && !call.muted
                    ? theme.success.text
                    : theme.warning.text,
                call.canMute ? _agents.toggleMicrophone : _agents.showVoice,
                compact: status.isEmpty ? '' : status[0],
              ),
              button(
                _Control.microphone,
                theme.accent.text,
                _agents.toggleMicrophone,
                compact: ' F8',
              ),
              Expanded(
                child: Text(
                  detail.isEmpty ? '' : '  $detail',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: theme.textSecondary),
                ),
              ),
              button(_Control.stop, theme.accent.text, _agents.stopVoiceReply),
              button(
                _Control.hangUp,
                theme.danger.text,
                _agents.closeVoice,
                compact: ' F9',
              ),
            ],
          );
        },
      ),
    );
  }

  String _meter(double level) {
    if (level <= 0.01 || !level.isFinite) return '•';
    return '▂▃▄▅▆▇█'[(level.clamp(0, 1) * 6).round()];
  }
}
