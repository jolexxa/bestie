import 'package:bestie_ui/src/input/hoverable.dart';
import 'package:bestie_ui/src/layout/layout_tokens.dart';
import 'package:bestie_ui/src/layout/span_line.dart';
import 'package:bestie_ui/src/theme/app_theme.dart';
import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

part 'key_hint.mapper.dart';

/// A key and the word for what it does: `Esc Stop`, `Ctrl+P Palette`.
@model
@MappableClass()
final class KeyHint with KeyHintMappable {
  const KeyHint(this.key, this.label, {this.icon = false});

  final String key;
  final String label;

  /// Whether [label] is a glyph rather than a word.
  final bool icon;

  /// Cells the hint takes: the key, a space and the label.
  int get width => UnicodeWidth.stringWidth('$key $label');
}

/// A hint's [key] alone, in the faint text, or the disabled text when it
/// does nothing right now.
TextSpan keyHintKeySpan(
  String key,
  AppThemeData theme, {
  bool enabled = true,
  Color? background,
}) => TextSpan(
  text: key,
  style: TextStyle(
    color: enabled ? theme.textFaint : theme.textDisabled,
    backgroundColor: background,
  ),
);

/// The style of a hint's word: bold in the muted text, or the disabled
/// text when it does nothing right now.
TextStyle _labelStyle(AppThemeData theme, {bool enabled = true}) => TextStyle(
  color: enabled ? theme.textMuted : theme.textDisabled,
  fontWeight: FontWeight.bold,
);

/// [hints] as spans: each key faint, its word bold in the muted text,
/// [readingGap] cells between one hint and the next. Disabled, both read
/// in the disabled text.
TextSpan keyHintSpans(
  List<KeyHint> hints,
  AppThemeData theme, {
  bool enabled = true,
}) => TextSpan(
  children: [
    for (var index = 0; index < hints.length; index++) ...[
      if (index > 0) TextSpan(text: ' ' * readingGap),
      keyHintKeySpan(hints[index].key, theme, enabled: enabled),
      TextSpan(
        text: ' ${hints[index].label}',
        style: _labelStyle(theme, enabled: enabled),
      ),
    ],
  ],
);

/// Cells [hints] take on one line with [readingGap] between them.
int keyHintsWidth(List<KeyHint> hints) {
  if (hints.isEmpty) return 0;
  return hints.fold(0, (sum, hint) => sum + hint.width) +
      readingGap * (hints.length - 1);
}

/// One line of [hints].
@view
class KeyHintLine extends StatelessComponent {
  const KeyHintLine(this.hints, {this.enabled = true, super.key});

  final List<KeyHint> hints;

  /// Whether the keys do anything right now.
  final bool enabled;

  @override
  Component build(BuildContext context) => SpanLine(
    keyHintSpans(hints, AppTheme.of(context), enabled: enabled),
  );
}

/// When a [KeyHintButton] names its key.
enum KeyShown {
  always,

  /// Only while hovered, on the button's hovered ground.
  onHover,

  /// Never, for when room runs out.
  never,
}

/// A control that is its own hint: the key, then the control's glyph as
/// the hint's label. The whole button lifts under the mouse and the glyph
/// lights. [keyShown] says when the key is named; [chip] sets the glyph on
/// a chip so it reads as a button on its own, and a key named on hover
/// joins it inside the chip.
@view
class KeyHintButton extends StatelessComponent {
  const KeyHintButton({
    required this.hint,
    required this.onTap,
    this.keyShown = KeyShown.always,
    this.chip = false,
    this.ink,
    super.key,
  });

  final KeyHint hint;
  final VoidCallback onTap;
  final KeyShown keyShown;
  final bool chip;

  /// The glyph's color at rest, in place of the muted text.
  final Color? ink;

  /// Cells the button takes at rest.
  static int widthOf(
    KeyHint hint, {
    KeyShown keyShown = KeyShown.always,
    bool chip = false,
  }) =>
      (keyShown == KeyShown.always
          ? UnicodeWidth.stringWidth(hint.key) + 1
          : 0) +
      UnicodeWidth.stringWidth(hint.label) +
      (chip ? 2 * pillPadding : 0);

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    return Hoverable(
      onTap: onTap,
      builder: (context, {required hovered}) {
        final ground = hovered && !chip ? theme.surfaceHover : null;
        final glyphGround = chip
            ? (hovered ? theme.surfaceChipHover : theme.surfaceChip)
            : ground;
        final padding = TextSpan(
          text: chip ? ' ' * pillPadding : '',
          style: TextStyle(backgroundColor: glyphGround),
        );
        final keySpans = [
          keyHintKeySpan(hint.key, theme, background: ground),
          TextSpan(
            text: ' ',
            style: TextStyle(backgroundColor: ground),
          ),
        ];
        final revealedKeySpans = [
          keyHintKeySpan(hint.key, theme, background: glyphGround),
          TextSpan(
            text: ' ',
            style: TextStyle(backgroundColor: glyphGround),
          ),
        ];
        return RichText(
          text: TextSpan(
            children: [
              if (keyShown == KeyShown.always) ...keySpans,
              padding,
              if (keyShown == KeyShown.onHover && hovered) ...revealedKeySpans,
              TextSpan(
                text: hint.label,
                style: TextStyle(
                  color: hovered ? theme.accent.text : ink ?? theme.textMuted,
                  backgroundColor: glyphGround,
                  fontWeight: hint.icon ? null : FontWeight.bold,
                ),
              ),
              padding,
            ],
          ),
          softWrap: false,
          maxLines: 1,
        );
      },
    );
  }
}
