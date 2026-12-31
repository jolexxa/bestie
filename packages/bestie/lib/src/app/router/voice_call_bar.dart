import 'dart:async';
import 'dart:math';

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

enum _Control { name, spinner, status, detail, stop, hangUp }

/// The meter has its own subscription so level changes only redraw this row.
@view
class VoiceCallBar extends StatefulComponent {
  const VoiceCallBar({super.key});

  @override
  State<VoiceCallBar> createState() => _VoiceCallBarState();
}

class _VoiceCallBarState extends State<VoiceCallBar> {
  static const _tapHint = '  Tap once.';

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
    if (!call.active) return const SizedBox.shrink();
    final status = _CallStatus(call);
    final details = _details(call);
    return Container(
      height: 1,
      color: theme.surfaceRaised,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth.toInt();
          const name = ' ◉ VOICE  ';
          const stop = '[Stop]';
          const hangUp = '[F9 Hang up]';
          final layout = DropOrder<_Control>(
            parts: [
              DropPart(_Control.name, ideal: UnicodeWidth.stringWidth(name)),
              if (call.phase == VoicePhase.connecting)
                const DropPart(_Control.spinner, ideal: 2),
              DropPart(_Control.status, ideal: status.fullWidth),
              DropPart(
                _Control.detail,
                ideal: width,
                min: details.isEmpty ? 0 : _tapHint.length,
              ),
              if (call.speaking)
                const DropPart(_Control.stop, ideal: stop.length + 1),
              const DropPart(_Control.hangUp, ideal: hangUp.length + 1),
            ],
            steps: [
              const DropStep.remove(_Control.name),
              const DropStep.shrink(_Control.hangUp, to: 5),
              const DropStep.shrink(_Control.detail, to: 0),
              if (call.canMute)
                DropStep.shrink(_Control.status, to: status.shortWidth + 2),
              DropStep.shrink(_Control.status, to: status.shortWidth),
              const DropStep.remove(_Control.stop),
              const DropStep.shrink(_Control.hangUp, to: 3),
              const DropStep.remove(_Control.spinner),
              DropStep.shrink(_Control.status, to: status.tinyWidth),
              const DropStep.shrink(_Control.status, to: 1),
              const DropStep.remove(_Control.hangUp),
              const DropStep.remove(_Control.status),
            ],
          ).fit(width);
          final room = layout.extentOf(_Control.detail)!;
          return Row(
            children: [
              if (layout.shows(_Control.name))
                _CallButton(
                  label: name,
                  role: theme.special,
                  onTap: _agents.showVoice,
                ),
              if (layout.shows(_Control.spinner)) ...[
                const InlineSpinner(),
                const SizedBox(width: 1),
              ],
              if (layout.extentOf(_Control.status) case final room?)
                _indicator(theme, call, status.fit(room)),
              Expanded(
                child: Text(
                  _fitDetail(details, room),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: theme.textSecondary),
                ),
              ),
              if (layout.shows(_Control.stop)) ...[
                const SizedBox(width: 1),
                _CallButton(
                  label: stop,
                  role: theme.accent,
                  onTap: _agents.stopVoiceReply,
                ),
              ],
              if (layout.extentOf(_Control.hangUp) case final room?) ...[
                const SizedBox(width: 1),
                _CallButton(
                  label: switch (room) {
                    3 => 'F9',
                    5 => '[F9]',
                    _ => hangUp,
                  },
                  role: theme.danger,
                  onTap: _agents.closeVoice,
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Component _indicator(
    AppThemeData theme,
    VoiceCallState call,
    String label,
  ) => switch (call.phase) {
    VoicePhase.muted || VoicePhase.listening => _CallButton(
      label: label,
      role: call.muted ? theme.warning : theme.success,
      onTap: _agents.toggleMicrophone,
      highlighted: true,
    ),
    VoicePhase.textOnly => _CallButton(
      label: label,
      role: theme.warning,
      onTap: _agents.showVoice,
    ),
    _ => Text(label, style: TextStyle(color: theme.info.text)),
  };

  List<String> _details(VoiceCallState call) {
    if (call.message case final message?) return ['  $message'];
    if (call.speaking) return const ['  Speaking', ' Speaking'];
    if (call.partial.isNotEmpty) return ['  ${call.partial}'];
    if (call.handsFree || !call.canMute) return const [];
    if (call.muted) {
      return const [
        '  Tap once. Mutes after you speak. Echo cancellation is off.',
        '  Tap once. Mutes after you speak.',
        '  Tap once. Auto-mutes.',
        _tapHint,
        ' Tap once',
      ];
    }
    return const [
      '  Mutes when you finish speaking.',
      '  One message',
      ' One turn',
    ];
  }

  String _fitDetail(List<String> details, int room) {
    if (room < 9 || details.isEmpty) return '';
    if (details.length == 1) return details.single;
    for (final detail in details) {
      if (detail.length <= room) return detail;
    }
    return '';
  }
}

@model
final class _CallStatus {
  factory _CallStatus(VoiceCallState call) => switch (call.phase) {
    VoicePhase.idle => const _CallStatus._('', '', '', ''),
    VoicePhase.connecting when call.id == null => const _CallStatus._(
      'Starting call…',
      'Starting…',
      '◌',
      '◌',
    ),
    VoicePhase.connecting => const _CallStatus._(
      'Loading voice models…',
      'Loading…',
      '◌',
      '◌',
    ),
    VoicePhase.textOnly => const _CallStatus._(
      '[Text only]',
      'Text only',
      '!',
      '!',
    ),
    VoicePhase.ending => const _CallStatus._('Ending…', 'Ending…', '…', '…'),
    VoicePhase.muted => _CallStatus._(
      call.handsFree ? '[⊘ Muted  F8 Unmute]' : '[⊘ Muted  F8 Talk]',
      '⊘ Muted F8',
      '⊘ F8',
      '⊘',
    ),
    VoicePhase.listening => _CallStatus._listening(
      _meter(call.previousLevel),
      _meter(call.level),
    ),
  };

  const _CallStatus._(this.full, this.short, this.tiny, this.icon);

  _CallStatus._listening(String previous, String current)
    : this._(
        '[$previous$current Listening  F8 Mute]',
        '$current Listening F8',
        '$current F8',
        current,
      );

  final String full;
  final String short;
  final String tiny;
  final String icon;

  int get fullWidth => UnicodeWidth.stringWidth(full);
  int get shortWidth => UnicodeWidth.stringWidth(short);
  int get tinyWidth => UnicodeWidth.stringWidth(tiny);

  String fit(int room) {
    if (fullWidth <= room) return full;
    if (shortWidth + 2 <= room) return '[$short]';
    if (shortWidth <= room) return short;
    if (tinyWidth <= room) return tiny;
    return icon;
  }

  static String _meter(double level) {
    if (level < 0.001 || !level.isFinite) return '•';
    const bars = '▂▃▄▅▆▇█';
    final decibels = 20 * log(level) / ln10;
    final fraction = ((decibels + 60) / 50).clamp(0.0, 1.0);
    return bars[(fraction * (bars.length - 1)).round()];
  }
}

@view
class _CallButton extends StatelessComponent {
  const _CallButton({
    required this.label,
    required this.role,
    required this.onTap,
    this.highlighted = false,
  });

  final String label;
  final RoleColors role;
  final VoidCallback onTap;
  final bool highlighted;

  @override
  Component build(BuildContext context) {
    final background = highlighted ? role.subtle : null;
    return Hoverable(
      onTap: onTap,
      builder: (context, {required hovered}) => Text(
        label,
        maxLines: 1,
        style: TextStyle(
          color: hovered ? role.onSolid : role.text,
          backgroundColor: hovered ? role.solid : background,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}
