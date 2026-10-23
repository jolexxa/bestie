import 'dart:math' as math;

import 'package:bestie_chat_view/src/view/details/detail_accent_theme.dart';
import 'package:bestie_chat_view/src/view/details/item_details.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// The inspector's header: an optional lead, a pill and the title, the facts
/// under them, and the Dbg switch at the right with its key beneath.
@view
class SummaryCard extends StatelessComponent {
  const SummaryCard({
    required this.details,
    required this.debug,
    required this.now,
    this.onToggleDebug,
    this.showsDebugSwitch = true,
    this.focused = false,
    this.fill,
    this.pillAccent,
    this.factsTrailing,
    this.leading,
    super.key,
  });

  final ItemDetails details;

  /// Whether the Dbg switch is on.
  final bool debug;

  /// The moment running facts count up to.
  final DateTime now;

  final VoidCallback? onToggleDebug;

  /// Whether the Dbg switch and its key are drawn. A short card never draws
  /// them.
  final bool showsDebugSwitch;

  /// Whether the pane holding the card has the keys: the card lights.
  final bool focused;

  /// The card's ground, in place of the card surface.
  final Color? fill;

  /// The role the pill wears when it differs from the title's.
  final ThemeRole? pillAccent;

  /// Drawn at the right of the facts row when the switch is not.
  final Component? factsTrailing;

  /// Drawn before the pill, a cell clear of it.
  final Component? leading;

  /// The switch's label, off and on.
  static const String debugOff = '○━ Dbg';
  static const String debugOn = '━● Dbg';

  /// The key that flips the switch, drawn under it.
  static const KeyHint debugHint = KeyHint('Ctrl+F', 'Debug');

  /// Between the facts.
  static const int factGap = 3;

  /// The switch over its hint, right-aligned, and the gap before them.
  static final int _switchColumn =
      hintGap +
      math.max(Chip.widthOf(debugOff, closable: false), debugHint.width);

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    final short = SizeClass.of(context).height == HeightClass.short;
    final switchShown = showsDebugSwitch && !short;
    final role = switch (details.accent.role) {
      final role? => theme.roleOf(role),
      null => null,
    };
    final pillRole = switch (pillAccent) {
      final accent? => theme.roleOf(accent),
      null => role,
    };
    final titleRow = Row(
      children: [
        if (leading case final leading?) ...[
          leading,
          const SizedBox(width: 1),
        ],
        if (details.pill case final pill?) ...[
          _Pill(pill: pill, role: pillRole),
          const SizedBox(width: 1),
        ],
        Expanded(
          child: Text(
            details.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: role?.text ?? theme.text,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        if (switchShown)
          _SwitchColumn(
            child: Chip(
              label: debug ? debugOn : debugOff,
              active: debug,
              role: ThemeRole.warning,
              enabled: details.debuggable,
              onTap: onToggleDebug,
            ),
          ),
      ],
    );
    return Container(
      color: fill ?? (focused ? theme.surfaceCardFocus : theme.surfaceCard),
      padding: EdgeInsets.only(
        left: insetPadding.toDouble(),
        right: hintGap.toDouble(),
        top: short ? 0 : cardPaddingRows.toDouble(),
        bottom: short ? 0 : cardPaddingRows.toDouble(),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          titleRow,
          if (!short)
            Row(
              children: [
                Expanded(
                  child: _Facts(
                    facts: [
                      for (final fact in details.measurements)
                        fact.displayAt(now),
                    ],
                    color: theme.textMuted,
                  ),
                ),
                if (switchShown)
                  _SwitchColumn(
                    child: KeyHintLine(
                      const [debugHint],
                      enabled: details.debuggable,
                    ),
                  )
                else
                  ?factsTrailing,
              ],
            ),
        ],
      ),
    );
  }
}

/// The column at the card's right that the switch and its hint share,
/// each set against its right edge.
class _SwitchColumn extends StatelessComponent {
  const _SwitchColumn({required this.child});

  final Component child;

  @override
  Component build(BuildContext context) => SizedBox(
    width: SummaryCard._switchColumn.toDouble(),
    child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [child]),
  );
}

/// A solid pill in the item's role, or a neutral one when it has none.
class _Pill extends StatelessComponent {
  const _Pill({required this.pill, required this.role});

  final SummaryPill pill;
  final RoleColors? role;

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    final fill = role?.solid ?? theme.surfaceSelected;
    final style = TextStyle(
      color: role?.onSolid ?? theme.textSecondary,
      backgroundColor: fill,
      fontWeight: FontWeight.bold,
    );
    final padding = ' ' * pillPadding;
    return Container(
      color: fill,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: switch (pill) {
          ToolPill(:final glyph, :final name) => [
            Text('$padding$glyph $name$padding', style: style),
          ],
          RunningPill(:final label) => [
            Text(padding, style: style),
            InlineSpinner(color: style.color, backgroundColor: fill),
            Text(' $label$padding', style: style),
          ],
        },
      ),
    );
  }
}

/// The facts that fit, dropped whole from the right.
class _Facts extends StatelessComponent {
  const _Facts({required this.facts, required this.color});

  final List<String> facts;
  final Color color;

  @override
  Component build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final gapped = [for (final fact in facts) _GappedFact(fact)];
      final layout = DropOrder<_GappedFact>(
        parts: [
          for (final fact in gapped) DropPart(fact, ideal: fact.width),
        ],
        steps: [for (final fact in gapped.reversed) DropStep.remove(fact)],
      ).fit(constraints.maxWidth.floor() + SummaryCard.factGap);
      return Text(
        gapped
            .where(layout.shows)
            .map((fact) => fact.text)
            .join(' ' * SummaryCard.factGap),
        maxLines: 1,
        style: TextStyle(color: color),
      );
    },
  );
}

/// One fact and the gap before it, kept or dropped together. The first
/// fact's gap is the room [_Facts] adds before fitting.
class _GappedFact {
  _GappedFact(this.text);

  final String text;

  int get width => SummaryCard.factGap + UnicodeWidth.stringWidth(text);
}
