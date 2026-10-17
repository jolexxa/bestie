import 'package:bestie_ui/src/format/formatters.dart';
import 'package:bestie_ui/src/layout/layout_tokens.dart';
import 'package:bestie_ui/src/theme/app_theme.dart';
import 'package:intentions/intentions.dart';
import 'package:meta/meta.dart';
import 'package:nocterm/nocterm.dart';

/// How full the context window is: [used] of [total] tokens, with how much
/// of the budget is still free.
@model
@immutable
final class ContextReading {
  const ContextReading({
    required this.used,
    required this.total,
    required this.remainingPercent,
  });

  final int used;
  final int total;
  final int remainingPercent;

  /// `48k/262k`.
  String get numbers => '${used.asCompactTokens}/${total.asCompactTokens}';

  /// Cells the numbers take.
  int get numbersWidth => UnicodeWidth.stringWidth(numbers);

  /// Cells the bar, a space and the numbers take.
  int get width => trackMin + 1 + numbersWidth;

  /// Below this much budget left the numbers warn.
  static const int warningPercent = 20;

  /// Below this much budget left the numbers alarm.
  static const int errorPercent = 10;

  @override
  bool operator ==(Object other) =>
      other is ContextReading &&
      other.used == used &&
      other.total == total &&
      other.remainingPercent == remainingPercent;

  @override
  int get hashCode => Object.hash(used, total, remainingPercent);
}

/// The meter's spans: a [trackMin]-cell bar filled by how much is used, then
/// the numbers; the bar is left out when [showBar] is false.
TextSpan contextMeterSpans(
  ContextReading reading,
  AppThemeData theme, {
  required bool showBar,
}) {
  final fraction = reading.total == 0 ? 0.0 : reading.used / reading.total;
  final filled = (fraction.clamp(0.0, 1.0) * trackMin).round();
  final numbersColor = reading.remainingPercent < ContextReading.errorPercent
      ? theme.danger.text
      : reading.remainingPercent < ContextReading.warningPercent
      ? theme.warning.text
      : theme.textSecondary;
  return TextSpan(
    children: [
      if (showBar) ...[
        TextSpan(
          text: '━' * filled,
          style: TextStyle(color: theme.progressIndicator),
        ),
        TextSpan(
          text: '${'━' * (trackMin - filled)} ',
          style: TextStyle(color: theme.progressTrack),
        ),
      ],
      TextSpan(
        text: reading.used.asCompactTokens,
        style: TextStyle(color: numbersColor),
      ),
      TextSpan(
        text: '/${reading.total.asCompactTokens}',
        style: TextStyle(color: theme.textFaint),
      ),
    ],
  );
}
