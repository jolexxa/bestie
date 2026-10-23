import 'dart:math' as math;

import 'package:bestie_ui/src/chrome/context_meter.dart';
import 'package:bestie_ui/src/chrome/key_hint.dart';
import 'package:bestie_ui/src/layout/drop_order.dart';
import 'package:bestie_ui/src/layout/layout_tokens.dart';
import 'package:bestie_ui/src/layout/size_class.dart';
import 'package:bestie_ui/src/layout/span_line.dart';
import 'package:bestie_ui/src/theme/app_theme.dart';
import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

part 'status_bar.mapper.dart';

/// What the status bar's left slot reads.
@model
sealed class StatusLeading {
  const StatusLeading();
}

/// The model answering, and how hard it is set to think.
@model
@MappableClass()
final class ModelReading extends StatusLeading with ModelReadingMappable {
  const ModelReading({required this.model, this.effortLevel, this.effortKey});

  /// The model's short name, or empty while none is up.
  final String model;

  /// The effort level when the model offers more than one, else null.
  final String? effortLevel;

  /// The key that steps the effort, shown before it when there is room.
  final String? effortKey;
}

/// The keys an overlay answers to, in place of the model.
@model
@MappableClass()
final class HintReading extends StatusLeading with HintReadingMappable {
  const HintReading(this.hints);

  final List<KeyHint> hints;
}

/// The status bar's parts, in row order. [effortKey] is drawn inside
/// [leading], before the effort.
enum StatusPart {
  focus,
  focusGap,
  leading,
  effortKey,
  paletteGap,
  palette,
  spendGap,
  spend,
  meterGap,
  meter,
}

/// The palette hint, which is how everything else is found.
const KeyHint paletteHint = KeyHint('Ctrl+P', 'Palette');

/// What the status bar gives up, first to go first, down to the palette key
/// and the meter's [numbersWidth]. The gaps between readings close from
/// [readingGap] to [hintGap] before any step applies.
List<DropStep<StatusPart>> statusBarSteps({required int numbersWidth}) => [
  const DropStep.remove(StatusPart.effortKey),
  const DropStep.remove(StatusPart.focus),
  const DropStep.remove(StatusPart.focusGap),
  const DropStep.remove(StatusPart.leading),
  const DropStep.remove(StatusPart.paletteGap),
  const DropStep.remove(StatusPart.spend),
  const DropStep.remove(StatusPart.spendGap),
  DropStep.shrink(StatusPart.meter, to: numbersWidth),
  DropStep.shrink(StatusPart.palette, to: paletteKeyWidth),
];

/// Cells the palette key alone takes.
final int paletteKeyWidth = UnicodeWidth.stringWidth(paletteHint.key);

/// One static row (two at XS) on the chrome surface: where Tab sends the
/// keys, then the model and effort level or an overlay's keys at the left;
/// the palette key, the balance and the context meter at the right.
@view
class StatusBar extends StatelessComponent {
  const StatusBar({
    required this.rows,
    required this.leading,
    this.focusHint,
    this.remaining,
    this.reading,
    super.key,
  });

  /// One row, or two with the hints above the balance and meter.
  final int rows;

  final StatusLeading leading;

  /// Where Tab sends the keys, when it sends them anywhere.
  final KeyHint? focusHint;

  /// Money left on the provider's account, when it keeps a balance.
  final double? remaining;

  /// The context window's fill, once a conversation has one.
  final ContextReading? reading;

  /// Below this balance the amount warns.
  static const double lowBalance = 1;

  /// The effort label before the level.
  static const String effortWord = 'effort';

  /// `left` after the balance.
  static const String leftWord = 'left';

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    final sidePadding = SizeClass.of(context).width.sidePadding;
    return Container(
      color: theme.surfaceChrome,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final room = constraints.maxWidth.toInt() - 2 * sidePadding;
          final parts = _parts();
          final steps = statusBarSteps(
            numbersWidth: reading?.numbersWidth ?? 0,
          );
          final rowParts = rows == 1
              ? [parts]
              : [
                  parts.where(_firstRow).toList(),
                  parts.where(_secondRow).toList(),
                ];
          return Column(
            children: [
              for (final partsOfRow in rowParts)
                _row(
                  theme,
                  sidePadding,
                  DropOrder(parts: partsOfRow, steps: steps).fit(room),
                  spendLeads: rows == 2 && partsOfRow != rowParts.first,
                ),
            ],
          );
        },
      ),
    );
  }

  static bool _firstRow(DropPart<StatusPart> part) => switch (part.key) {
    StatusPart.focus ||
    StatusPart.focusGap ||
    StatusPart.leading ||
    StatusPart.effortKey ||
    StatusPart.paletteGap ||
    StatusPart.palette => true,
    _ => false,
  };

  static bool _secondRow(DropPart<StatusPart> part) => !_firstRow(part);

  List<DropPart<StatusPart>> _parts() => [
    if (focusHint case final focusHint?) ...[
      DropPart(StatusPart.focus, ideal: focusHint.width),
      const DropPart(StatusPart.focusGap, ideal: readingGap, min: hintGap),
    ],
    DropPart(StatusPart.leading, ideal: _leadingWidth),
    if (leading case ModelReading(
      effortLevel: _?,
      effortKey: final effortKey?,
    ))
      DropPart(
        StatusPart.effortKey,
        ideal: UnicodeWidth.stringWidth(effortKey) + 1,
      ),
    const DropPart(StatusPart.paletteGap, ideal: readingGap, min: hintGap),
    DropPart(StatusPart.palette, ideal: paletteHint.width),
    if (remaining case final remaining?) ...[
      const DropPart(StatusPart.spendGap, ideal: readingGap, min: hintGap),
      DropPart(StatusPart.spend, ideal: _spendWidth(remaining)),
    ],
    if (reading case final reading?) ...[
      const DropPart(StatusPart.meterGap, ideal: readingGap, min: hintGap),
      DropPart(StatusPart.meter, ideal: reading.width),
    ],
  ];

  int get _leadingWidth => switch (leading) {
    ModelReading(:final model, :final effortLevel) =>
      UnicodeWidth.stringWidth(model) +
          (effortLevel == null
              ? 0
              : labelGap +
                    UnicodeWidth.stringWidth('$effortWord $effortLevel')),
    HintReading(:final hints) => keyHintsWidth(hints),
  };

  static String _amountOf(double remaining) =>
      '\$${remaining.toStringAsFixed(2)}';

  int _spendWidth(double remaining) =>
      UnicodeWidth.stringWidth('${_amountOf(remaining)} $leftWord');

  Component _row(
    AppThemeData theme,
    int sidePadding,
    DropLayout<StatusPart> layout, {
    required bool spendLeads,
  }) {
    final left = <TextSpan>[];
    final right = <TextSpan>[];
    void place(StatusPart part, StatusPart gap, TextSpan span) {
      final extent = layout.extentOf(part);
      if (extent == null) return;
      final side = switch (part) {
        StatusPart.focus || StatusPart.leading => left,
        StatusPart.spend when spendLeads => left,
        _ => right,
      };
      if (side.isNotEmpty) {
        side.add(
          TextSpan(text: ' ' * math.min(layout.extentOf(gap) ?? 0, readingGap)),
        );
      }
      side.add(span);
    }

    if (focusHint case final focusHint?) {
      place(
        StatusPart.focus,
        StatusPart.focus,
        keyHintSpans([focusHint], theme),
      );
    }
    place(
      StatusPart.leading,
      StatusPart.focusGap,
      _leadingSpans(theme, showsEffortKey: layout.shows(StatusPart.effortKey)),
    );
    place(
      StatusPart.palette,
      StatusPart.paletteGap,
      _paletteSpans(theme, layout.extentOf(StatusPart.palette) ?? 0),
    );
    if (remaining case final remaining?) {
      place(
        StatusPart.spend,
        StatusPart.spendGap,
        _spendSpans(theme, remaining),
      );
    }
    if (reading case final reading?) {
      place(
        StatusPart.meter,
        StatusPart.meterGap,
        contextMeterSpans(
          reading,
          theme,
          showBar: (layout.extentOf(StatusPart.meter) ?? 0) >= reading.width,
        ),
      );
    }
    final padding = ' ' * sidePadding;
    return SizedBox(
      height: 1,
      child: Row(
        children: [
          Text(padding),
          SpanLine(TextSpan(children: left)),
          Expanded(child: Container(color: theme.surfaceChrome)),
          SpanLine(TextSpan(children: right)),
          Text(padding),
        ],
      ),
    );
  }

  /// The palette hint, or its key alone when its word does not fit.
  static TextSpan _paletteSpans(AppThemeData theme, int extent) =>
      extent >= paletteHint.width
      ? keyHintSpans(const [paletteHint], theme)
      : keyHintKeySpan(paletteHint.key, theme);

  TextSpan _leadingSpans(
    AppThemeData theme, {
    required bool showsEffortKey,
  }) => switch (leading) {
    ModelReading(:final model, :final effortLevel, :final effortKey) =>
      TextSpan(
        children: [
          TextSpan(
            text: model,
            style: TextStyle(color: theme.textMuted),
          ),
          if (effortLevel != null) ...[
            TextSpan(text: ' ' * labelGap),
            if (effortKey case final effortKey? when showsEffortKey) ...[
              keyHintKeySpan(effortKey, theme),
              const TextSpan(text: ' '),
            ],
            TextSpan(
              text: '$effortWord ',
              style: TextStyle(color: theme.textFaint),
            ),
            TextSpan(
              text: effortLevel,
              style: TextStyle(color: theme.chatReasoning),
            ),
          ],
        ],
      ),
    HintReading(:final hints) => keyHintSpans(hints, theme),
  };

  TextSpan _spendSpans(AppThemeData theme, double remaining) => TextSpan(
    children: [
      TextSpan(
        text: _amountOf(remaining),
        style: TextStyle(
          color: remaining < lowBalance ? theme.warning.text : theme.textMuted,
        ),
      ),
      TextSpan(
        text: ' $leftWord',
        style: TextStyle(color: theme.textFaint),
      ),
    ],
  );
}
