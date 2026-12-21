import 'package:best_text/src/core/editing_ops.dart';
import 'package:best_text/src/core/indent.dart';
import 'package:best_text/src/intent/editor_intent.dart';
import 'package:nocterm/nocterm.dart' show KeyboardEvent, LogicalKey;

/// One row of the keymap: which events it takes and what they mean.
final class _Binding {
  const _Binding(this.matches, this.intent);

  final bool Function(KeyboardEvent event) matches;
  final EditorIntent Function(KeyboardEvent event) intent;
}

/// Turns keyboard events into editor intents.
///
/// Ctrl+C and Tab fall through so the host can quit or move focus; Tab is
/// taken only when an [IndentPolicy] is on or a token is being typed. Up,
/// Down, PageUp and PageDown fall through in a single-line field. While
/// the popup is open the arrows, Tab, Enter and Escape drive it.
final class EditorKeymap {
  /// A keymap for a field that is [multiline], indents per [indent] and
  /// treats the keys around a token per [tokenMode].
  const EditorKeymap({
    required this.multiline,
    required this.indent,
    this.tokenMode = TokenMode.none,
  });

  /// Whether vertical motion and newlines are meaningful.
  final bool multiline;

  /// Whether Tab and Shift+Tab indent.
  final IndentPolicy indent;

  /// What Tab, the arrows, Enter and Escape do around a token.
  final TokenMode tokenMode;

  /// The intent for [event], or null when the editor leaves it alone.
  EditorIntent? intentFor(KeyboardEvent event) {
    for (final binding in _bindings) {
      if (binding.matches(event)) return binding.intent(event);
    }
    // Enhanced terminal protocols also supply text for shortcut chords.
    if (event.logicalKey == LogicalKey.tab ||
        event.matches(LogicalKey.keyC, ctrl: true) ||
        event.isMetaPressed ||
        (event.isControlPressed && !event.isAltPressed)) {
      return null;
    }
    final character = event.character ?? _characterFor(event.logicalKey);
    return character == null ? null : InsertText(character);
  }

  List<_Binding> get _bindings => [
    ..._popupBindings,
    _Binding(
      (event) =>
          event.logicalKey == LogicalKey.tab &&
          tokenMode == TokenMode.draft &&
          !event.isShiftPressed,
      (_) => const AcceptToken(),
    ),
    _Binding(
      (event) => event.logicalKey == LogicalKey.tab && indent.isOn,
      (event) => event.isShiftPressed ? const Outdent() : const Indent(),
    ),
    _Binding(
      (event) =>
          event.logicalKey == LogicalKey.enter &&
          (event.isShiftPressed ||
              event.isControlPressed ||
              event.isAltPressed),
      (_) => const InsertNewline(),
    ),
    _Binding(
      (event) => event.matches(LogicalKey.keyJ, ctrl: true),
      (_) => const InsertNewline(),
    ),
    _Binding(
      (event) => event.logicalKey == LogicalKey.enter,
      (_) => const Submit(),
    ),
    _Binding(
      (event) =>
          event.logicalKey == LogicalKey.backspace && _wordModifier(event),
      (_) => const DeleteWordBackward(),
    ),
    _Binding(
      (event) =>
          (event.logicalKey == LogicalKey.delete && _wordModifier(event)) ||
          event.matches(LogicalKey.keyD, alt: true, ctrl: false),
      (_) => const DeleteWordForward(),
    ),
    _Binding(
      (event) => event.logicalKey == LogicalKey.backspace,
      (_) => const DeleteBackward(),
    ),
    _Binding(
      (event) => event.logicalKey == LogicalKey.delete,
      (_) => const DeleteForward(),
    ),
    _Binding(
      (event) => _wordJump(event, LogicalKey.arrowLeft, LogicalKey.keyB),
      (event) => MoveByWord(Direction.backward, extend: event.isShiftPressed),
    ),
    _Binding(
      (event) => _wordJump(event, LogicalKey.arrowRight, LogicalKey.keyF),
      (event) => MoveByWord(Direction.forward, extend: event.isShiftPressed),
    ),
    _Binding(
      (event) => event.logicalKey == LogicalKey.arrowLeft,
      (event) =>
          MoveByGrapheme(Direction.backward, extend: event.isShiftPressed),
    ),
    _Binding(
      (event) => event.logicalKey == LogicalKey.arrowRight,
      (event) =>
          MoveByGrapheme(Direction.forward, extend: event.isShiftPressed),
    ),
    _Binding(
      (event) => multiline && event.logicalKey == LogicalKey.arrowUp,
      (event) => MoveByLine(Direction.backward, extend: event.isShiftPressed),
    ),
    _Binding(
      (event) => multiline && event.logicalKey == LogicalKey.arrowDown,
      (event) => MoveByLine(Direction.forward, extend: event.isShiftPressed),
    ),
    _Binding(
      (event) => multiline && event.logicalKey == LogicalKey.pageUp,
      (event) => MoveByPage(Direction.backward, extend: event.isShiftPressed),
    ),
    _Binding(
      (event) => multiline && event.logicalKey == LogicalKey.pageDown,
      (event) => MoveByPage(Direction.forward, extend: event.isShiftPressed),
    ),
    _Binding(
      (event) => event.logicalKey == LogicalKey.home && event.isControlPressed,
      (event) =>
          MoveToDocumentEdge(Direction.backward, extend: event.isShiftPressed),
    ),
    _Binding(
      (event) => event.logicalKey == LogicalKey.end && event.isControlPressed,
      (event) =>
          MoveToDocumentEdge(Direction.forward, extend: event.isShiftPressed),
    ),
    _Binding(
      (event) => event.logicalKey == LogicalKey.home,
      (event) =>
          MoveToLineEdge(Direction.backward, extend: event.isShiftPressed),
    ),
    _Binding(
      (event) => event.logicalKey == LogicalKey.end,
      (event) =>
          MoveToLineEdge(Direction.forward, extend: event.isShiftPressed),
    ),
    _Binding(
      (event) => event.matches(LogicalKey.keyA, ctrl: true),
      (_) => const SelectAll(),
    ),
    _Binding(
      (event) => event.matches(LogicalKey.keyX, ctrl: true),
      (_) => const Cut(),
    ),
    _Binding(
      (event) => event.matches(LogicalKey.keyT, ctrl: true),
      (_) => const Transpose(),
    ),
    _Binding(
      (event) =>
          (event.logicalKey == LogicalKey.keyZ &&
              _primaryModifier(event) &&
              event.isShiftPressed) ||
          event.matches(LogicalKey.keyY, ctrl: true),
      (_) => const Redo(),
    ),
    _Binding(
      (event) => event.logicalKey == LogicalKey.keyZ && _primaryModifier(event),
      (_) => const Undo(),
    ),
  ];

  List<_Binding> get _popupBindings => switch (tokenMode) {
    TokenMode.none || TokenMode.draft => const [],
    TokenMode.popup => [
      _Binding(
        (event) => event.logicalKey == LogicalKey.arrowUp,
        (_) => const MoveSuggestion(Direction.backward),
      ),
      _Binding(
        (event) => event.logicalKey == LogicalKey.arrowDown,
        (_) => const MoveSuggestion(Direction.forward),
      ),
      _Binding(
        (event) =>
            (event.logicalKey == LogicalKey.tab ||
                event.logicalKey == LogicalKey.enter) &&
            !event.isShiftPressed,
        (_) => const AcceptSuggestion(),
      ),
      _Binding(
        (event) => event.logicalKey == LogicalKey.escape,
        (_) => const DismissPopup(),
      ),
    ],
  };

  /// Ctrl or Alt (Option on macOS terminals) makes a key act word-wise.
  static bool _wordModifier(KeyboardEvent event) =>
      event.isControlPressed || event.isAltPressed;

  /// Ctrl, or Cmd on terminals that report it.
  static bool _primaryModifier(KeyboardEvent event) =>
      event.isControlPressed || event.isMetaPressed;

  /// A word jump is a modified [arrow], or the emacs chord [emacsKey]
  /// (Alt+B / Alt+F) that macOS Terminal sends for Option+arrow.
  static bool _wordJump(
    KeyboardEvent event,
    LogicalKey arrow,
    LogicalKey emacsKey,
  ) =>
      (event.logicalKey == arrow && _wordModifier(event)) ||
      event.matches(emacsKey, alt: true, ctrl: false);

  /// The printable character a key stands for when the event carries none.
  static String? _characterFor(LogicalKey key) => _printable[key];

  static final Map<LogicalKey, String> _printable = {
    LogicalKey.space: ' ',
    LogicalKey.exclamation: '!',
    LogicalKey.quoteDbl: '"',
    LogicalKey.numberSign: '#',
    LogicalKey.dollar: r'$',
    LogicalKey.percent: '%',
    LogicalKey.ampersand: '&',
    LogicalKey.quoteSingle: "'",
    LogicalKey.parenthesisLeft: '(',
    LogicalKey.parenthesisRight: ')',
    LogicalKey.asterisk: '*',
    LogicalKey.add: '+',
    LogicalKey.comma: ',',
    LogicalKey.minus: '-',
    LogicalKey.period: '.',
    LogicalKey.slash: '/',
    LogicalKey.colon: ':',
    LogicalKey.semicolon: ';',
    LogicalKey.less: '<',
    LogicalKey.equal: '=',
    LogicalKey.greater: '>',
    LogicalKey.question: '?',
    LogicalKey.at: '@',
    LogicalKey.bracketLeft: '[',
    LogicalKey.backslash: r'\',
    LogicalKey.bracketRight: ']',
    LogicalKey.caret: '^',
    LogicalKey.underscore: '_',
    LogicalKey.backquote: '`',
    LogicalKey.braceLeft: '{',
    LogicalKey.bar: '|',
    LogicalKey.braceRight: '}',
    LogicalKey.tilde: '~',
    LogicalKey.digit0: '0',
    LogicalKey.digit1: '1',
    LogicalKey.digit2: '2',
    LogicalKey.digit3: '3',
    LogicalKey.digit4: '4',
    LogicalKey.digit5: '5',
    LogicalKey.digit6: '6',
    LogicalKey.digit7: '7',
    LogicalKey.digit8: '8',
    LogicalKey.digit9: '9',
  };
}
