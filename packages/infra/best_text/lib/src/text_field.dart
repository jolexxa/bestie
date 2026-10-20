// Vendored verbatim from nocterm; lints relaxed until decomposition.
// ignore_for_file: avoid_equals_and_hash_code_on_mutable_classes
// ignore_for_file: avoid_positional_boolean_parameters
// ignore_for_file: avoid_setters_without_getters, comment_references
// ignore_for_file: lines_longer_than_80_chars, prefer_asserts_with_message
// ignore_for_file: public_member_api_docs

import 'dart:async';
import 'dart:math' as math;

import 'package:best_text/src/text_field/cursor_movement.dart';
import 'package:characters/characters.dart';
import 'package:nocterm/nocterm.dart'
    hide
        CursorStyle,
        InputDecoration,
        RenderTextField,
        TextEditingController,
        TextField,
        TextSelection,
        ValueChanged;
import 'package:nocterm/nocterm.dart'
    as selection_utils
    show getCharacterIndexAtLocalPosition, paintTextWithSelection;

/// Controls the text being edited.
class TextEditingController {
  TextEditingController({String? text})
    : _text = text ?? '',
      _selection = TextSelection.collapsed(offset: text?.length ?? 0);

  String _text;
  TextSelection _selection;
  final _listeners = <VoidCallback>[];

  /// The current text being edited.
  String get text => _text;
  set text(String newText) {
    if (_text != newText) {
      _text = newText;
      _selection = TextSelection.collapsed(offset: newText.length);
      notifyListeners();
    }
  }

  /// The current selection.
  TextSelection get selection => _selection;
  set selection(TextSelection newSelection) {
    if (_selection != newSelection) {
      _selection = newSelection;
      notifyListeners();
    }
  }

  /// Clear the text.
  void clear() {
    text = '';
  }

  /// Add a listener.
  void addListener(VoidCallback listener) {
    _listeners.add(listener);
  }

  /// Remove a listener.
  void removeListener(VoidCallback listener) {
    _listeners.remove(listener);
  }

  /// Notify all listeners.
  void notifyListeners() {
    for (final listener in _listeners) {
      listener();
    }
  }

  /// Dispose of the controller.
  void dispose() {
    _listeners.clear();
  }
}

/// Text selection representation.
class TextSelection {
  const TextSelection({
    required this.baseOffset,
    required this.extentOffset,
  });

  const TextSelection.collapsed({required int offset})
    : baseOffset = offset,
      extentOffset = offset;

  final int baseOffset;
  final int extentOffset;

  bool get isCollapsed => baseOffset == extentOffset;
  int get start => math.min(baseOffset, extentOffset);
  int get end => math.max(baseOffset, extentOffset);

  TextSelection copyWith({int? baseOffset, int? extentOffset}) {
    return TextSelection(
      baseOffset: baseOffset ?? this.baseOffset,
      extentOffset: extentOffset ?? this.extentOffset,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TextSelection &&
        other.baseOffset == baseOffset &&
        other.extentOffset == extentOffset;
  }

  @override
  int get hashCode => Object.hash(baseOffset, extentOffset);
}

/// A Material Design text field for terminal UI.
class TextField extends StatefulComponent {
  const TextField({
    super.key,
    this.controller,
    this.focused = false,
    this.onFocusChange,
    this.decoration,
    this.style,
    this.placeholder,
    this.placeholderStyle,
    this.textAlign = TextAlign.left,
    this.readOnly = false,
    this.obscureText = false,
    this.obscuringCharacter = '•',
    this.maxLines = 1,
    this.minLines,
    this.maxLength,
    this.onChanged,
    this.onEditingComplete,
    this.onSubmitted,
    this.onPaste,
    this.onCopy,
    this.onKeyEvent,
    this.enabled = true,
    this.cursorColor,
    this.cursorStyle = CursorStyle.block,
    this.cursorBlinkRate,
    this.selectionColor,
    this.onSelectionColor,
    this.showCursor = true,
    this.width,
    this.height,
    this.wordJumpStyle,
  }) : assert(maxLines == null || maxLines > 0),
       assert(minLines == null || minLines > 0),
       assert(
         (maxLines == null) || (minLines == null) || (maxLines >= minLines),
         "minLines can't be greater than maxLines",
       ),
       assert(
         !obscureText || maxLines == 1,
         'Obscured fields cannot be multiline.',
       ),
       assert(maxLength == null || maxLength > 0);

  final TextEditingController? controller;
  final bool focused;
  final ValueChanged<bool>? onFocusChange;
  final InputDecoration? decoration;
  final TextStyle? style;
  final String? placeholder;
  final TextStyle? placeholderStyle;
  final TextAlign textAlign;
  final bool readOnly;
  final bool obscureText;
  final String obscuringCharacter;
  final int? maxLines;
  final int? minLines;
  final int? maxLength;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onEditingComplete;
  final ValueChanged<String>? onSubmitted;

  /// Callback invoked when text is pasted.
  /// Return `true` to indicate the paste was handled (skip default insertion).
  /// Return `false` or null to proceed with default insertion.
  final bool Function(String pastedText)? onPaste;

  /// Receives text leaving the field for the clipboard: a mouse press
  /// released over a non-collapsed selection, or a cut.
  ///
  /// Never called with empty text, for keyboard-only selection, or when
  /// [obscureText] is set. When null, text is copied with [ClipboardManager].
  final void Function(String text)? onCopy;

  /// Callback invoked when a key event occurs, before TextField processes it.
  /// Return `true` to indicate the event was handled (TextField will skip processing).
  /// Return `false` to let TextField handle the event normally.
  /// This allows parent widgets to intercept keys like arrow up/down for custom handling.
  final bool Function(KeyboardEvent event)? onKeyEvent;
  final bool enabled;

  /// The color of the text cursor.
  ///
  /// If null, defaults to the theme's [TuiThemeData.primary] color.
  final Color? cursorColor;
  final CursorStyle cursorStyle;
  final Duration? cursorBlinkRate;

  /// The color of the text selection highlight.
  ///
  /// If null, defaults to the theme's [TuiThemeData.selection].
  final Color? selectionColor;

  /// Foreground color for text drawn on top of [selectionColor].
  ///
  /// If null, defaults to the theme's [TuiThemeData.onSelection].
  final Color? onSelectionColor;
  final bool showCursor;
  final double? width;
  final double? height;

  /// Where a forward word jump lands. Defaults to the host platform's
  /// shell convention.
  final WordJumpStyle? wordJumpStyle;

  @override
  State<TextField> createState() => _TextFieldState();
}

class _TextFieldState extends State<TextField> {
  late TextEditingController _controller;
  bool _controllerIsInternal = false;
  Timer? _cursorTimer;
  bool _cursorVisible = true;
  int _viewOffset = 0; // For horizontal scrolling

  // Reference to the render object for cursor movement
  RenderTextField? _renderTextField;

  void _handleSelectionChangeFromRenderObject(TextSelection newSelection) {
    setState(() {
      _controller.selection = newSelection;
    });
    // Request focus if not already focused (e.g., user clicked in the field)
    if (!component.focused) {
      component.onFocusChange?.call(true);
    }
  }

  @override
  void initState() {
    super.initState();

    if (component.controller == null) {
      _controller = TextEditingController();
      _controllerIsInternal = true;
    } else {
      _controller = component.controller!;
    }

    _controller.addListener(_handleControllerChanged);

    if (component.focused && component.showCursor) {
      _startCursorBlink();
    }
  }

  @override
  void dispose() {
    _stopCursorBlink();
    _controller.removeListener(_handleControllerChanged);

    if (_controllerIsInternal) {
      _controller.dispose();
    }

    super.dispose();
  }

  void _handleControllerChanged() {
    component.onChanged?.call(_controller.text);
    setState(_updateViewOffset);
  }

  @override
  void didUpdateComponent(TextField oldComponent) {
    super.didUpdateComponent(oldComponent);

    // Handle focus changes or blink rate changes
    if (component.focused != oldComponent.focused ||
        component.cursorBlinkRate != oldComponent.cursorBlinkRate) {
      if (component.focused && component.showCursor) {
        _startCursorBlink();
      } else {
        _stopCursorBlink();
      }
    }
  }

  void _startCursorBlink() {
    _cursorVisible = true;
    _cursorTimer?.cancel();

    // Check if blinking is disabled (null blink rate means static cursor)
    if (component.cursorBlinkRate == null) {
      // Non-blinking cursor - always visible
      _cursorVisible = true;
      return;
    }

    // Start blinking with specified rate
    _cursorTimer = Timer.periodic(component.cursorBlinkRate!, (timer) {
      setState(() {
        _cursorVisible = !_cursorVisible;
      });
    });
  }

  void _stopCursorBlink() {
    _cursorTimer?.cancel();
    _cursorTimer = null;
    _cursorVisible = false;
  }

  void _updateViewOffset() {
    // Simple horizontal scrolling for single-line fields
    if (component.maxLines == 1 && component.width != null) {
      final text = _controller.text;
      final cursorPos = _controller.selection.extentOffset;

      // Account for borders and padding to get actual content width
      final decoration = component.decoration ?? const InputDecoration();
      final padding =
          decoration.contentPadding ??
          const EdgeInsets.symmetric(horizontal: 1);
      final horizontalPadding = padding.left + padding.right;
      final borderWidth = decoration.border != null
          ? 2.0
          : 0.0; // 1 on each side
      // Reserve 1 column for cursor display
      final maxVisibleWidth =
          (component.width! - borderWidth - horizontalPadding - 1).toInt();

      if (maxVisibleWidth <= 0) return; // No space to display text

      // Calculate visual column position of cursor (accounting for wide characters)
      final textBeforeCursor = text.substring(
        0,
        math.min(cursorPos, text.length),
      );
      final cursorVisualColumn = UnicodeWidth.stringWidth(textBeforeCursor);

      // Calculate visual width of currently visible text
      var viewOffsetVisualColumn = 0;
      if (_viewOffset > 0 && _viewOffset <= text.length) {
        viewOffsetVisualColumn = UnicodeWidth.stringWidth(
          text.substring(0, _viewOffset),
        );
      }

      // Adjust view offset to keep cursor visible
      if (cursorVisualColumn < viewOffsetVisualColumn) {
        // Cursor moved before visible area - scroll left
        // Find the character offset that corresponds to the cursor's visual position
        _viewOffset = cursorPos;
      } else if (cursorVisualColumn >=
          viewOffsetVisualColumn + maxVisibleWidth) {
        // Cursor moved after visible area - scroll right
        // We need to find a view offset such that the cursor is visible
        var newOffset = 0;
        var visualWidth = 0;

        // Find the rightmost offset that still shows the cursor
        final graphemes = text.characters.toList();
        for (var i = 0; i <= math.min(cursorPos, graphemes.length); i++) {
          if (i < graphemes.length) {
            final graphemeWidth = UnicodeWidth.graphemeWidth(graphemes[i]);
            if (cursorVisualColumn - visualWidth <= maxVisibleWidth - 1) {
              newOffset = i;
            }
            visualWidth += graphemeWidth;
          }
        }
        _viewOffset = newOffset;
      }
    }
  }

  bool _handleKeyEvent(KeyboardEvent event) {
    if (component.readOnly || !component.enabled) {
      return false;
    }

    // Allow parent widgets to intercept key events first
    if (component.onKeyEvent != null && component.onKeyEvent!(event)) {
      return true;
    }

    // Let Ctrl+C bubble up to allow app termination
    if (event.logicalKey == LogicalKey.keyC && event.isControlPressed) {
      return false;
    }

    final key = event.logicalKey;

    // Handle Tab/Shift+Tab for focus navigation
    if (key == LogicalKey.tab) {
      // Don't consume tab keys - let them bubble up for focus navigation
      return false;
    }

    // Handle newline insertion: Shift+Enter, Ctrl+Enter, Alt+Enter, or Ctrl+J
    // With kitty keyboard protocol enabled, terminals can distinguish modified Enter.
    // Ctrl+J (linefeed) is a universal fallback that works in all terminals.
    if (key == LogicalKey.enter &&
        (event.isShiftPressed ||
            event.isControlPressed ||
            event.isAltPressed)) {
      if (component.maxLines != 1) {
        _insertText('\n');
      }
      return true;
    } else if (event.matches(LogicalKey.keyJ, ctrl: true)) {
      // Ctrl+J = universal newline fallback (works in all terminals)
      if (component.maxLines != 1) {
        _insertText('\n');
      }
      return true;
    } else if (key == LogicalKey.enter) {
      // Plain Enter submits in all fields (both single-line and multi-line)
      component.onEditingComplete?.call();
      component.onSubmitted?.call(_controller.text);
      return true;
    } else if (key == LogicalKey.backspace && _hasWordModifier(event)) {
      _deleteWordBackward();
      return true;
    } else if (key == LogicalKey.delete && _hasWordModifier(event)) {
      _deleteWordForward();
      return true;
    } else if (event.matches(LogicalKey.keyD, alt: true, ctrl: false)) {
      _deleteWordForward();
      return true;
    } else if (key == LogicalKey.backspace) {
      _handleBackspace();
      return true;
    } else if (key == LogicalKey.delete) {
      _handleDelete();
      return true;
    } else if (_isWordJump(event, LogicalKey.arrowLeft, LogicalKey.keyB)) {
      _moveCursorByWord(-1, event.isShiftPressed);
      return true;
    } else if (_isWordJump(event, LogicalKey.arrowRight, LogicalKey.keyF)) {
      _moveCursorByWord(1, event.isShiftPressed);
      return true;
    } else if (key == LogicalKey.arrowLeft && event.isShiftPressed) {
      _moveCursor(-1, true);
      return true;
    } else if (key == LogicalKey.arrowRight && event.isShiftPressed) {
      _moveCursor(1, true);
      return true;
    } else if (key == LogicalKey.arrowUp &&
        event.isShiftPressed &&
        component.maxLines != 1) {
      _moveCursorVertically(-1, true);
      return true;
    } else if (key == LogicalKey.arrowDown &&
        event.isShiftPressed &&
        component.maxLines != 1) {
      _moveCursorVertically(1, true);
      return true;
    } else if (key == LogicalKey.arrowLeft) {
      _moveCursor(-1, false);
      return true;
    } else if (key == LogicalKey.arrowRight) {
      _moveCursor(1, false);
      return true;
    } else if (key == LogicalKey.arrowUp && component.maxLines != 1) {
      _moveCursorVertically(-1, false);
      return true;
    } else if (key == LogicalKey.arrowDown && component.maxLines != 1) {
      _moveCursorVertically(1, false);
      return true;
    } else if (key == LogicalKey.home) {
      _moveCursorToStart();
      return true;
    } else if (key == LogicalKey.end) {
      _moveCursorToEnd();
      return true;
    } else if (event.matches(LogicalKey.keyA, ctrl: true)) {
      _selectAll();
      return true;
    } else if (event.matches(LogicalKey.keyX, ctrl: true)) {
      _cut();
      return true;
    } else if (event.matches(LogicalKey.keyT, ctrl: true)) {
      _transposeCharacters();
      return true;
    } else {
      // Use the character from the event if available (supports UTF-8 and composed characters)
      if (event.character != null) {
        _insertText(event.character!);
        return true;
      }

      // Fallback to getting character from key
      final char = _getCharacterFromKey(key);
      if (char != null) {
        _insertText(char);
        return true;
      }
    }

    return false;
  }

  String? _getCharacterFromKey(LogicalKey key) {
    // Map common printable keys to characters
    if (key == LogicalKey.space) return ' ';
    if (key == LogicalKey.exclamation) return '!';
    if (key == LogicalKey.quoteDbl) return '"';
    if (key == LogicalKey.numberSign) return '#';
    if (key == LogicalKey.dollar) return r'$';
    if (key == LogicalKey.percent) return '%';
    if (key == LogicalKey.ampersand) return '&';
    if (key == LogicalKey.quoteSingle) return "'";
    if (key == LogicalKey.parenthesisLeft) return '(';
    if (key == LogicalKey.parenthesisRight) return ')';
    if (key == LogicalKey.asterisk) return '*';
    if (key == LogicalKey.add) return '+';
    if (key == LogicalKey.comma) return ',';
    if (key == LogicalKey.minus) return '-';
    if (key == LogicalKey.period) return '.';
    if (key == LogicalKey.slash) return '/';
    if (key == LogicalKey.colon) return ':';
    if (key == LogicalKey.semicolon) return ';';
    if (key == LogicalKey.less) return '<';
    if (key == LogicalKey.equal) return '=';
    if (key == LogicalKey.greater) return '>';
    if (key == LogicalKey.question) return '?';
    if (key == LogicalKey.at) return '@';
    if (key == LogicalKey.bracketLeft) return '[';
    if (key == LogicalKey.backslash) return r'\';
    if (key == LogicalKey.bracketRight) return ']';
    if (key == LogicalKey.caret) return '^';
    if (key == LogicalKey.underscore) return '_';
    if (key == LogicalKey.backquote) return '`';
    if (key == LogicalKey.braceLeft) return '{';
    if (key == LogicalKey.bar) return '|';
    if (key == LogicalKey.braceRight) return '}';
    if (key == LogicalKey.tilde) return '~';

    // Digits
    if (key == LogicalKey.digit0) return '0';
    if (key == LogicalKey.digit1) return '1';
    if (key == LogicalKey.digit2) return '2';
    if (key == LogicalKey.digit3) return '3';
    if (key == LogicalKey.digit4) return '4';
    if (key == LogicalKey.digit5) return '5';
    if (key == LogicalKey.digit6) return '6';
    if (key == LogicalKey.digit7) return '7';
    if (key == LogicalKey.digit8) return '8';
    if (key == LogicalKey.digit9) return '9';

    // Letters - character is already provided in the event, this is just fallback
    // Note: This method is rarely used now since event.character is preferred

    return null;
  }

  void _insertText(String char) {
    final text = _controller.text;
    final selection = _controller.selection;

    // Clamp selection offsets to valid range to handle race conditions
    // where text may have been modified externally (e.g., by onChanged callback)
    final textLength = text.length;
    final clampedStart = selection.start.clamp(0, textLength);
    final clampedEnd = selection.end.clamp(0, textLength);
    final clampedExtentOffset = selection.extentOffset.clamp(0, textLength);
    final isCollapsed = clampedStart == clampedEnd;

    // Check if we're at max length
    if (component.maxLength != null) {
      final currentLength = text.characters.length;
      final insertLength = char.characters.length;
      final deleteLength = isCollapsed ? 0 : (clampedEnd - clampedStart);

      if (currentLength - deleteLength + insertLength > component.maxLength!) {
        return;
      }
    }

    String newText;
    int newOffset;

    if (!isCollapsed) {
      // Replace selected text
      newText =
          text.substring(0, clampedStart) + char + text.substring(clampedEnd);
      newOffset = clampedStart + char.length;
    } else {
      // Insert at cursor position
      newText =
          text.substring(0, clampedExtentOffset) +
          char +
          text.substring(clampedExtentOffset);
      newOffset = clampedExtentOffset + char.length;
    }

    _controller.text = newText;
    _controller.selection = TextSelection.collapsed(offset: newOffset);

    // Reset target column after text modification
    _renderTextField?.resetTargetColumn();
  }

  void _handleBackspace() {
    if (_deleteSelection()) return;
    final cursor = _cursor;
    if (cursor == 0) return;
    final before = _controller.text.substring(0, cursor).characters;
    _deleteRange(before.skipLast(1).toString().length, cursor);
  }

  void _handleDelete() {
    if (_deleteSelection()) return;
    final text = _controller.text;
    final cursor = _cursor;
    if (cursor >= text.length) return;
    _deleteRange(
      cursor,
      cursor + text.substring(cursor).characters.first.length,
    );
  }

  void _deleteWordBackward() {
    if (_deleteSelection()) return;
    _deleteRange(_words.previousStart(_controller.text, _cursor), _cursor);
  }

  void _deleteWordForward() {
    if (_deleteSelection()) return;
    _deleteRange(_cursor, _words.nextStop(_controller.text, _cursor));
  }

  /// Deletes the selected text; false when the selection is collapsed.
  bool _deleteSelection() {
    final selection = _controller.selection;
    final length = _controller.text.length;
    final start = selection.start.clamp(0, length);
    final end = selection.end.clamp(0, length);
    if (start == end) return false;
    _deleteRange(start, end);
    return true;
  }

  void _deleteRange(int start, int end) {
    final text = _controller.text;
    _controller.text = text.substring(0, start) + text.substring(end);
    _controller.selection = TextSelection.collapsed(offset: start);
  }

  int get _cursor =>
      _controller.selection.extentOffset.clamp(0, _controller.text.length);

  WordNavigation get _words =>
      WordNavigation(component.wordJumpStyle ?? WordJumpStyle.host);

  void _moveCursor(int delta, bool extendSelection) {
    _renderTextField?.moveCursorHorizontally(delta, extendSelection);
  }

  /// Ctrl or Alt (Option on macOS terminals) makes a key act word-wise.
  static bool _hasWordModifier(KeyboardEvent event) =>
      event.isControlPressed || event.isAltPressed;

  /// A word jump is a modified [arrow], or the emacs chord [emacsKey]
  /// (Alt+B / Alt+F) that macOS Terminal sends for Option+arrow.
  static bool _isWordJump(
    KeyboardEvent event,
    LogicalKey arrow,
    LogicalKey emacsKey,
  ) =>
      (event.logicalKey == arrow && _hasWordModifier(event)) ||
      event.matches(emacsKey, alt: true, ctrl: false);

  void _moveCursorByWord(int direction, bool extendSelection) {
    _renderTextField?.moveCursorByWord(direction, extendSelection);
  }

  void _transposeCharacters() {
    final text = _controller.text;
    final selection = _controller.selection;

    if (selection.extentOffset == 0 || text.length < 2) return;

    final chars = text.characters.toList();
    final pos = selection.extentOffset;

    // Find character positions
    var charCount = 0;
    var charIndex = 0;
    for (var i = 0; i < chars.length; i++) {
      if (charCount >= pos) {
        charIndex = i;
        break;
      }
      charCount += chars[i].length;
    }

    if (charIndex >= chars.length) {
      charIndex = chars.length - 1;
    }

    // Transpose characters
    if (charIndex > 0) {
      final temp = chars[charIndex - 1];
      chars[charIndex - 1] =
          chars[charIndex == chars.length ? charIndex - 1 : charIndex];
      chars[charIndex == chars.length ? charIndex - 1 : charIndex] = temp;

      _controller.text = chars.join();

      // Move cursor forward if not at end
      if (pos < text.length) {
        _moveCursor(1, false);
      }
    }
  }

  void _moveCursorVertically(int direction, bool extendSelection) {
    _renderTextField?.moveCursorVertically(direction, extendSelection);
  }

  void _moveCursorToStart() {
    _controller.selection = const TextSelection.collapsed(offset: 0);
    _renderTextField?.resetTargetColumn();
  }

  void _moveCursorToEnd() {
    _controller.selection = TextSelection.collapsed(
      offset: _controller.text.length,
    );
    _renderTextField?.resetTargetColumn();
  }

  void _selectAll() {
    _controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _controller.text.length,
    );
  }

  /// The selected text with offsets clamped to the current text, or null
  /// when the selection is collapsed.
  String? get _selectedText {
    final text = _controller.text;
    final selection = _controller.selection;
    final start = selection.start.clamp(0, text.length);
    final end = selection.end.clamp(0, text.length);
    if (start >= end) return null;
    return text.substring(start, end);
  }

  void _sendToClipboard(String text) =>
      (component.onCopy ?? ClipboardManager.copy)(text);

  void _handleSelectionCompleted() {
    if (component.obscureText) return;
    final text = _selectedText;
    if (text != null) _sendToClipboard(text);
  }

  void _cut() {
    final text = _selectedText;
    if (text == null) return;
    _deleteSelection();
    _sendToClipboard(text);
  }

  bool _handlePaste(String text) {
    if (component.readOnly || !component.enabled) return false;
    _pasteText(text);
    return true;
  }

  /// Normalizes line endings for the field's line mode, then inserts the text
  /// unless [TextField.onPaste] claims it.
  void _pasteText(String text) {
    if (text.isEmpty) return;
    final normalized = component.maxLines == 1
        ? text.replaceAll(RegExp(r'[\r\n]+'), ' ')
        : text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final handled = component.onPaste?.call(normalized) ?? false;
    if (!handled) _insertText(normalized);
  }

  @override
  Component build(BuildContext context) {
    final decoration = component.decoration ?? const InputDecoration();
    final isFocused = component.focused;

    // Prepare display text (for obscuring only)
    final actualText = _controller.text;
    var displayText = actualText;
    if (component.obscureText) {
      displayText = component.obscuringCharacter * displayText.length;
    }

    // Handle view offset for single-line fields
    if (component.maxLines == 1 && component.width != null) {
      final padding =
          decoration.contentPadding ??
          const EdgeInsets.symmetric(horizontal: 1);
      final horizontalPadding = padding.left + padding.right;
      final borderWidth = decoration.border != null ? 2.0 : 0.0;
      // Reserve 1 column for cursor display
      final maxVisibleWidth =
          (component.width! - borderWidth - horizontalPadding - 1).toInt();

      if (maxVisibleWidth > 0 && _viewOffset < displayText.length) {
        // Extract the visible portion based on visual width, not character count
        // We need to iterate through grapheme clusters, not individual chars
        final graphemes = displayText.characters.toList();

        if (_viewOffset < graphemes.length) {
          final startIdx = _viewOffset;
          var endIdx = _viewOffset;
          var visualWidth = 0;

          // Find how many graphemes fit in the visible width
          while (endIdx < graphemes.length && visualWidth < maxVisibleWidth) {
            final graphemeWidth = UnicodeWidth.graphemeWidth(graphemes[endIdx]);
            if (visualWidth + graphemeWidth <= maxVisibleWidth) {
              visualWidth += graphemeWidth;
              endIdx++;
            } else {
              break;
            }
          }

          // Reconstruct the visible text from graphemes
          displayText = graphemes.sublist(startIdx, endIdx).join();
        } else {
          displayText = '';
        }
      }
    }

    // Resolve colors from theme if not provided
    final theme = TuiTheme.of(context);
    final effectiveCursorColor = component.cursorColor ?? theme.primary;
    final effectiveSelectionColor = component.selectionColor ?? theme.selection;
    final effectiveOnSelectionColor =
        component.onSelectionColor ?? theme.onSelection;

    // Build the text field content
    Component content = _TextFieldContent(
      text: actualText,
      placeholder: component.placeholder,
      style: component.style,
      placeholderStyle: component.placeholderStyle,
      selection: _controller.selection,
      viewOffset: _viewOffset,
      cursorVisible: _cursorVisible && isFocused && component.showCursor,
      cursorColor: effectiveCursorColor,
      cursorStyle: component.cursorStyle,
      selectionColor: effectiveSelectionColor,
      onSelectionColor: effectiveOnSelectionColor,
      textAlign: component.textAlign,
      maxLines: component.maxLines,
      isFocused: isFocused, // Pass focus state to render object
      obscureText: component.obscureText,
      obscuringCharacter: component.obscuringCharacter,
      wordNavigation: _words,
      onSelectionChange: _handleSelectionChangeFromRenderObject,
      onSelectionDragEnd: _handleSelectionCompleted,
      onRenderObjectCreate: (renderObject) {
        _renderTextField = renderObject;
      },
    );

    // Apply decoration
    if (decoration.border != null || decoration.fillColor != null) {
      content = Container(
        width: component.width,
        height: component.height ?? (component.maxLines ?? 1).toDouble() + 2,
        padding:
            decoration.contentPadding ??
            const EdgeInsets.symmetric(horizontal: 1),
        decoration: BoxDecoration(
          border: isFocused
              ? decoration.focusedBorder ?? decoration.border
              : decoration.border,
          color: decoration.fillColor,
        ),
        child: content,
      );
    }

    // Wrap with Focusable for keyboard input
    return Focusable(
      focused: isFocused,
      onKeyEvent: _handleKeyEvent,
      onPaste: _handlePaste,
      child: content,
    );
  }
}

/// Internal component for rendering text field content
class _TextFieldContent extends SingleChildRenderObjectComponent {
  const _TextFieldContent({
    required this.text,
    required this.selection,
    required this.viewOffset,
    required this.cursorVisible,
    required this.textAlign,
    required this.isFocused,
    required this.wordNavigation,
    this.placeholder,
    this.style,
    this.placeholderStyle,
    this.cursorColor,
    this.cursorStyle = CursorStyle.block,
    this.selectionColor,
    this.onSelectionColor,
    this.maxLines,
    this.obscureText = false,
    this.obscuringCharacter = '•',
    this.onSelectionChange,
    this.onSelectionDragEnd,
    this.onRenderObjectCreate,
  });

  final String text;
  final String? placeholder;
  final TextStyle? style;
  final TextStyle? placeholderStyle;
  final TextSelection selection;
  final int viewOffset;
  final bool cursorVisible;
  final Color? cursorColor;
  final CursorStyle cursorStyle;
  final Color? selectionColor;
  final Color? onSelectionColor;
  final TextAlign textAlign;
  final int? maxLines;
  final bool isFocused;
  final bool obscureText;
  final String obscuringCharacter;
  final WordNavigation wordNavigation;
  final void Function(TextSelection)? onSelectionChange;
  final VoidCallback? onSelectionDragEnd;
  final void Function(RenderTextField)? onRenderObjectCreate;

  @override
  RenderObject createRenderObject(BuildContext context) {
    final renderObject = RenderTextField(
      text: text,
      placeholder: placeholder,
      style: style,
      placeholderStyle: placeholderStyle,
      selection: selection,
      viewOffset: viewOffset,
      cursorVisible: cursorVisible,
      cursorColor: cursorColor,
      cursorStyle: cursorStyle,
      selectionColor: selectionColor,
      onSelectionColor: onSelectionColor,
      textAlign: textAlign,
      maxLines: maxLines,
      isFocused: isFocused,
      obscureText: obscureText,
      obscuringCharacter: obscuringCharacter,
      wordNavigation: wordNavigation,
      onSelectionChange: onSelectionChange,
      onSelectionDragEnd: onSelectionDragEnd,
    );
    onRenderObjectCreate?.call(renderObject);
    return renderObject;
  }

  @override
  void updateRenderObject(BuildContext context, RenderTextField renderObject) {
    renderObject
      ..text = text
      ..placeholder = placeholder
      ..style = style
      ..placeholderStyle = placeholderStyle
      ..selection = selection
      ..viewOffset = viewOffset
      ..cursorVisible = cursorVisible
      ..cursorColor = cursorColor
      ..cursorStyle = cursorStyle
      ..selectionColor = selectionColor
      ..onSelectionColor = onSelectionColor
      ..textAlign = textAlign
      ..maxLines = maxLines
      ..isFocused = isFocused
      ..obscureText = obscureText
      ..obscuringCharacter = obscuringCharacter
      ..wordNavigation = wordNavigation;
  }
}

/// Render object for text field
class RenderTextField extends RenderObject
    with MouseTrackerAnnotationProvider
    implements ImeCursorAnchor {
  RenderTextField({
    required String text,
    required TextSelection selection,
    required int viewOffset,
    required bool cursorVisible,
    required TextAlign textAlign,
    required bool isFocused,
    required WordNavigation wordNavigation,
    String? placeholder,
    TextStyle? style,
    TextStyle? placeholderStyle,
    Color? cursorColor,
    CursorStyle cursorStyle = CursorStyle.block,
    Color? selectionColor,
    Color? onSelectionColor,
    int? maxLines,
    bool obscureText = false,
    String obscuringCharacter = '•',
    this.onSelectionChange,
    this.onSelectionDragEnd,
  }) : _text = text,
       _placeholder = placeholder,
       _style = style,
       _placeholderStyle = placeholderStyle,
       _selection = selection,
       _viewOffset = viewOffset,
       _cursorVisible = cursorVisible,
       _cursorColor = cursorColor,
       _cursorStyle = cursorStyle,
       _selectionColor = selectionColor,
       _onSelectionColor = onSelectionColor,
       _textAlign = textAlign,
       _maxLines = maxLines,
       _isFocused = isFocused,
       _obscureText = obscureText,
       _obscuringCharacter = obscuringCharacter,
       _wordNavigation = wordNavigation {
    _updateMouseAnnotation();
  }

  String _text;
  String? _placeholder;
  TextStyle? _style;
  TextStyle? _placeholderStyle;
  TextSelection _selection;
  int _viewOffset;
  bool _cursorVisible;
  Color? _cursorColor;
  CursorStyle _cursorStyle;
  Color? _selectionColor;
  Color? _onSelectionColor;
  TextAlign _textAlign;

  @override
  bool hitTestSelf(Offset position) => true;
  int? _maxLines;
  bool _isFocused;
  bool _obscureText;
  String _obscuringCharacter;
  WordNavigation _wordNavigation;
  set wordNavigation(WordNavigation value) => _wordNavigation = value;

  // Callback for selection changes
  final void Function(TextSelection)? onSelectionChange;

  /// Called when a mouse press is released over a non-collapsed selection.
  final VoidCallback? onSelectionDragEnd;

  // Store the layout result for proper Unicode rendering
  TextLayoutResult? _layoutResult;

  // Track target visual column for vertical movement
  int? _targetVisualColumn;

  // First visible line in the multi-line viewport. For maxLines == 1 (or null)
  // this stays at 0 and the existing horizontal _viewOffset is used instead.
  int _firstVisibleLine = 0;

  // Mouse interaction state
  MouseTrackerAnnotation? _mouseAnnotation;
  int? _dragAnchorOffset;
  final _doubleClick = DoubleClickDetector();

  @override
  MouseTrackerAnnotation? get annotation => _mouseAnnotation;

  set text(String value) {
    if (_text != value) {
      _text = value;
      markNeedsLayout();
    }
  }

  set placeholder(String? value) {
    if (_placeholder != value) {
      _placeholder = value;
      if (_text.isEmpty) {
        markNeedsLayout();
      }
    }
  }

  set style(TextStyle? value) {
    if (_style != value) {
      _style = value;
      markNeedsPaint();
    }
  }

  set placeholderStyle(TextStyle? value) {
    if (_placeholderStyle != value) {
      _placeholderStyle = value;
      markNeedsPaint();
    }
  }

  set selection(TextSelection value) {
    if (_selection != value) {
      _selection = value;
      _ensureCursorVisible();
      markNeedsPaint();
    }
  }

  set viewOffset(int value) {
    if (_viewOffset != value) {
      _viewOffset = value;
      markNeedsPaint();
    }
  }

  set cursorVisible(bool value) {
    if (_cursorVisible != value) {
      _cursorVisible = value;
      markNeedsPaint();
    }
  }

  set cursorColor(Color? value) {
    if (_cursorColor != value) {
      _cursorColor = value;
      markNeedsPaint();
    }
  }

  set cursorStyle(CursorStyle value) {
    if (_cursorStyle != value) {
      _cursorStyle = value;
      markNeedsPaint();
    }
  }

  set selectionColor(Color? value) {
    if (_selectionColor != value) {
      _selectionColor = value;
      markNeedsPaint();
    }
  }

  set onSelectionColor(Color? value) {
    if (_onSelectionColor != value) {
      _onSelectionColor = value;
      markNeedsPaint();
    }
  }

  set textAlign(TextAlign value) {
    if (_textAlign != value) {
      _textAlign = value;
      markNeedsPaint();
    }
  }

  set maxLines(int? value) {
    if (_maxLines != value) {
      _maxLines = value;
      markNeedsLayout();
    }
  }

  set isFocused(bool value) {
    if (_isFocused != value) {
      _isFocused = value;
      markNeedsPaint();
    }
  }

  set obscureText(bool value) {
    if (_obscureText != value) {
      _obscureText = value;
      markNeedsLayout();
    }
  }

  set obscuringCharacter(String value) {
    if (_obscuringCharacter != value) {
      _obscuringCharacter = value;
      if (_obscureText) {
        markNeedsLayout();
      }
    }
  }

  /// Move cursor horizontally
  void moveCursorHorizontally(int direction, bool extendSelection) {
    if (_layoutResult == null) return;

    final newOffset = CursorMovement.moveCursorHorizontally(
      text: _text,
      currentOffset: _selection.extentOffset,
      direction: direction,
    );

    _moveExtentTo(newOffset, extendSelection);
  }

  /// Move cursor vertically
  void moveCursorVertically(int direction, bool extendSelection) {
    if (_layoutResult == null) return;

    // Get current position if we don't have a target column
    if (_targetVisualColumn == null) {
      final currentPos = CursorMovement.getCursorPosition(
        layoutResult: _layoutResult!,
        text: _text,
        cursorOffset: _selection.extentOffset,
      );
      _targetVisualColumn = currentPos.visualColumn;
    }

    final newOffset = CursorMovement.moveCursorVertically(
      layoutResult: _layoutResult!,
      text: _text,
      currentOffset: _selection.extentOffset,
      direction: direction,
      targetVisualColumn: _targetVisualColumn!,
    );

    _moveExtentTo(newOffset, extendSelection, keepTargetColumn: true);
  }

  /// Move cursor by word
  void moveCursorByWord(int direction, bool extendSelection) {
    _moveExtentTo(
      _wordNavigation.jump(_text, _selection.extentOffset, direction),
      extendSelection,
    );
  }

  /// Move cursor to start of current line
  void moveCursorToLineStart(bool extendSelection) {
    if (_layoutResult == null) return;

    final newOffset = CursorMovement.moveCursorToLineStart(
      layoutResult: _layoutResult!,
      text: _text,
      currentOffset: _selection.extentOffset,
    );

    _moveExtentTo(newOffset, extendSelection);
  }

  /// Move cursor to end of current line
  void moveCursorToLineEnd(bool extendSelection) {
    if (_layoutResult == null) return;

    final newOffset = CursorMovement.moveCursorToLineEnd(
      layoutResult: _layoutResult!,
      text: _text,
      currentOffset: _selection.extentOffset,
    );

    _moveExtentTo(newOffset, extendSelection);
  }

  /// Reset target visual column (used when text changes)
  void resetTargetColumn() {
    _targetVisualColumn = null;
  }

  /// Moves the selection extent to [offset], collapsing unless extending.
  void _moveExtentTo(
    int offset,
    bool extendSelection, {
    bool keepTargetColumn = false,
  }) {
    _commitSelection(
      extendSelection
          ? _selection.copyWith(extentOffset: offset)
          : TextSelection.collapsed(offset: offset),
      keepTargetColumn: keepTargetColumn,
    );
  }

  /// Applies [selection], scrolls the cursor into view, and notifies.
  void _commitSelection(
    TextSelection selection, {
    bool keepTargetColumn = false,
  }) {
    if (selection == _selection) return;
    _selection = selection;
    if (!keepTargetColumn) _targetVisualColumn = null;
    _ensureCursorVisible();
    onSelectionChange?.call(selection);
    markNeedsPaint();
  }

  /// Returns the terminal screen coordinates (column, row) of the text cursor,
  /// or null if the cursor position cannot be determined or the field is not focused.
  ///
  /// This is used by the binding layer to position the physical terminal cursor
  /// so that IME (Input Method Editor) composition windows (e.g. Chinese Pinyin)
  /// appear at the correct location instead of flickering across the screen
  /// during differential rendering.
  ///
  /// The position is returned even when the cursor is in its blink-off phase
  /// so the IME window stays anchored at the correct location.
  @override
  Offset? getImeCursorPosition() {
    if (!_isFocused || _layoutResult == null) {
      return null;
    }

    final lines = _layoutResult!.lines;

    if (_text.isEmpty && _placeholder == null) {
      // Empty field - cursor at beginning
      final globalOffset = _globalPaintOffset;
      return Offset(globalOffset.dx, globalOffset.dy);
    }

    // Find which line the cursor is on (same logic as _paintCursor)
    var charCount = 0;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final lineLength = line.length;

      if (charCount + lineLength >= _selection.extentOffset ||
          i == lines.length - 1) {
        final positionInLine = (_selection.extentOffset - charCount).clamp(
          0,
          lineLength,
        );

        // Calculate visual position using Unicode width
        final textBeforeCursor = line.substring(0, positionInLine);
        final visualColumn = UnicodeWidth.stringWidth(textBeforeCursor);

        // Combine global offset with cursor position within the field.
        // Subtract _firstVisibleLine so the IME anchor tracks the painted
        // caret row (see _paintCursor) when a multi-line field is scrolled.
        final globalOffset = _globalPaintOffset;
        return Offset(
          globalOffset.dx + visualColumn,
          globalOffset.dy + (i - _firstVisibleLine),
        );
      }

      charCount += lineLength;
      // Only add 1 for actual newline characters, not wrapped lines.
      // Check the character right after this line's content in the
      // original text.
      if (i < lines.length - 1 &&
          charCount < _text.length &&
          _text[charCount] == '\n') {
        charCount++;
      }
    }

    return null;
  }

  /// Recompute [_firstVisibleLine] so the cursor stays inside the viewport.
  /// Mirrors the horizontal scroll pattern in [_StatefulTextFieldState._updateViewOffset].
  /// No-op for single-line or unbounded-height fields (those don't scroll vertically).
  void _ensureCursorVisible() {
    final maxLines = _maxLines;
    if (_layoutResult == null || maxLines == null || maxLines == 1) {
      _firstVisibleLine = 0;
      return;
    }
    final lines = _layoutResult!.lines;
    if (lines.length <= maxLines) {
      _firstVisibleLine = 0;
      return;
    }
    final cursorLine = CursorMovement.getCursorPosition(
      layoutResult: _layoutResult!,
      text: _text,
      cursorOffset: _selection.extentOffset,
    ).line;
    if (cursorLine < _firstVisibleLine) {
      _firstVisibleLine = cursorLine;
    } else if (cursorLine >= _firstVisibleLine + maxLines) {
      _firstVisibleLine = cursorLine - maxLines + 1;
    }
    _firstVisibleLine = _firstVisibleLine.clamp(0, lines.length - maxLines);
  }

  // --- Mouse interaction ---

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _mouseAnnotation?.validForMouseTracker = true;
  }

  @override
  void detach() {
    _mouseAnnotation?.validForMouseTracker = false;
    super.detach();
  }

  @override
  bool hitTest(HitTestResult result, {required Offset position}) {
    final bounds = Rect.fromLTWH(0, 0, size.width, size.height);
    if (!bounds.contains(position)) return false;

    if (result is MouseHitTestResult && _mouseAnnotation != null) {
      result.addWithPosition(target: this, localPosition: position);
    }

    return hitTestSelf(position);
  }

  void _updateMouseAnnotation() {
    _mouseAnnotation?.validForMouseTracker = false;
    _mouseAnnotation = MouseTrackerAnnotation(
      dragPolicy: DragPolicy.capture,
      onGesture: (update) => switch (update) {
        GestureBegan(:final anchor) => _handlePointerDown(anchor),
        GestureDragged(:final position) => _handlePointerMove(position),
        GestureEnded() => _handlePointerUp(),
        GestureCancelled() => _dragAnchorOffset = null,
      },
      renderObject: this,
    );
  }

  Offset get _globalPaintOffset => globalPaintOffsetOf(this);

  int _getCharIndexFromMousePosition(int mouseX, int mouseY) {
    final gpo = _globalPaintOffset;
    final localX = mouseX - gpo.dx;
    // Translate viewport-local y into layout-line y. For maxLines == 1 (or
    // null), _firstVisibleLine stays at 0 so this is a no-op.
    final localY = (mouseY - gpo.dy) + _firstVisibleLine;

    // For obscured text, the layout lines contain obscuring characters (e.g. '•')
    // which may have different byte lengths than the real text. We must pass the
    // obscured text so character index computation matches the visual layout.
    final textForHitTest = _obscureText
        ? _obscuringCharacter * _text.length
        : _text;

    final charIndex = selection_utils.getCharacterIndexAtLocalPosition(
      localPos: Offset(localX, localY),
      text: textForHitTest,
      lines: _layoutResult?.lines ?? const [],
    );

    // For single-line fields with horizontal scrolling, the visible text starts
    // at _viewOffset but the layout contains the full text. The local x=0
    // corresponds to the character at _viewOffset, so we must add the offset.
    if (_maxLines == 1 && _viewOffset > 0) {
      return (charIndex + _viewOffset).clamp(0, _text.length);
    }

    return charIndex;
  }

  void _handlePointerDown(Offset position) {
    if (_layoutResult == null) return;

    final charIndex = _getCharIndexFromMousePosition(
      position.dx.toInt(),
      position.dy.toInt(),
    );

    if (_doubleClick.press(position)) {
      _selectWordAt(charIndex);
      _dragAnchorOffset = null;
      return;
    }

    _dragAnchorOffset = charIndex;

    final newSelection = TextSelection.collapsed(offset: charIndex);
    _commitSelection(newSelection);
  }

  void _handlePointerMove(Offset position) {
    if (_dragAnchorOffset == null || _layoutResult == null) return;

    final charIndex = _getCharIndexFromMousePosition(
      position.dx.toInt(),
      position.dy.toInt(),
    );

    final newSelection = TextSelection(
      baseOffset: _dragAnchorOffset!,
      extentOffset: charIndex,
    );

    _commitSelection(newSelection);
  }

  void _handlePointerUp() {
    _dragAnchorOffset = null;
    if (!_selection.isCollapsed) onSelectionDragEnd?.call();
  }

  void _selectWordAt(int offset) {
    if (_text.isEmpty) return;
    final range = WordNavigation.rangeAt(_text, offset);
    _commitSelection(
      TextSelection(baseOffset: range.start, extentOffset: range.end),
    );
  }

  @override
  void performLayout() {
    // Use TextLayoutEngine for proper Unicode text wrapping
    var textToLayout = _text.isEmpty && _placeholder != null
        ? _placeholder!
        : _text;

    // Apply text obscuring if needed
    if (_obscureText && _text.isNotEmpty) {
      textToLayout = _obscuringCharacter * _text.length;
    }

    // Reserve 1 column for the cursor block to be displayed within bounds
    // This ensures the cursor doesn't appear to go "into the wall" at line ends
    final availableWidth = constraints.maxWidth.isFinite
        ? constraints.maxWidth.toInt()
        : 80;
    final maxWidth = (availableWidth - 1)
        .clamp(1, double.infinity)
        .toInt(); // Reserve space for cursor

    // Only pass maxLines to the layout engine for single-line fields, where it
    // serves to disable wrapping. Multi-line fields lay out the full wrapped
    // text and clip vertically via _firstVisibleLine + size below — otherwise
    // wrapped content past maxLines is unreachable by the cursor.
    final config = TextLayoutConfig(
      softWrap: _maxLines != 1, // Enable wrapping for multi-line fields
      textAlign: _textAlign,
      maxLines: _maxLines == 1 ? 1 : null,
      maxWidth: maxWidth,
      hangWhitespace: false,
    );

    _layoutResult = TextLayoutEngine.layout(textToLayout, config);

    // Visible viewport height = min(laid-out lines, maxLines).
    final layoutLines = _layoutResult!.lines.length;
    final visibleLines = _maxLines == null
        ? layoutLines
        : math.min(layoutLines, _maxLines!);
    size = constraints.constrain(
      Size(
        constraints.maxWidth,
        visibleLines.toDouble(),
      ),
    );

    _ensureCursorVisible();
  }

  @override
  void paint(TerminalCanvas canvas, Offset offset) {
    super.paint(canvas, offset);

    if (_layoutResult == null) return;

    final textStyle = _text.isEmpty && _placeholder != null
        ? (_placeholderStyle ?? const TextStyle(color: Colors.gray))
        : (_style ?? const TextStyle());

    final lines = _layoutResult!.lines;
    final alignmentWidth = size.width.toInt();
    final firstLine = _firstVisibleLine;
    final viewportHeight = _maxLines ?? lines.length;
    final lastLine = math.min(lines.length, firstLine + viewportHeight);

    // Paint visible lines from the layout result. The absolute `i` is passed
    // as lineIndex (selection painting maps it back to a char offset in _text)
    // while the canvas y is offset by -firstLine.
    for (var i = firstLine; i < lastLine; i++) {
      final line = lines[i];

      // Calculate horizontal offset based on text alignment
      final xOffset =
          offset.dx +
          TextLayoutEngine.calculateAlignmentOffset(
            line,
            alignmentWidth,
            _textAlign,
          );

      // Apply justification if needed
      var displayLine = line;
      if (_textAlign == TextAlign.justify && i < lines.length - 1) {
        displayLine = TextLayoutEngine.justifyLine(line, alignmentWidth);
      }

      _paintLineWithSelection(
        canvas,
        Offset(xOffset, offset.dy + (i - firstLine)),
        displayLine,
        textStyle,
        i,
      );
    }

    // Paint cursor only for the focused field
    if (_cursorVisible && _isFocused) {
      _paintCursor(canvas, offset);
    }
  }

  void _paintLineWithSelection(
    TerminalCanvas canvas,
    Offset offset,
    String line,
    TextStyle style,
    int lineIndex,
  ) {
    selection_utils.paintTextWithSelection(
      canvas: canvas,
      offset: offset,
      line: line,
      style: style,
      lineIndex: lineIndex,
      text: _text,
      lines: _layoutResult?.lines ?? const [],
      selectionStart: _selection.isCollapsed ? null : _selection.start,
      selectionEnd: _selection.isCollapsed ? null : _selection.end,
      selection: _selectionColor ?? Colors.blue,
      onSelection: _onSelectionColor ?? Colors.white,
    );
  }

  void _paintCursor(TerminalCanvas canvas, Offset offset) {
    if (_layoutResult == null) return;

    final cursorColor = _cursorColor ?? Colors.white;
    final lines = _layoutResult!.lines;

    if (_text.isEmpty && _placeholder == null) {
      // Empty field - show cursor at beginning
      _drawCursorAtPosition(canvas, offset, ' ', 0, cursorColor);
      return;
    }

    // Find which line the cursor is on
    final viewportHeight = _maxLines ?? lines.length;
    var charCount = 0;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final lineLength = line.length;

      // Check if cursor is on this line
      if (charCount + lineLength >= _selection.extentOffset ||
          i == lines.length - 1) {
        // Cursor is outside the visible viewport — don't paint it.
        if (i < _firstVisibleLine || i >= _firstVisibleLine + viewportHeight) {
          break;
        }

        final positionInLine = (_selection.extentOffset - charCount).clamp(
          0,
          lineLength,
        );

        // Calculate visual position using Unicode width
        final textBeforeCursor = line.substring(0, positionInLine);
        final visualColumn = UnicodeWidth.stringWidth(textBeforeCursor);

        final cursorOffset =
            offset +
            Offset(visualColumn.toDouble(), (i - _firstVisibleLine).toDouble());

        // Get the character at cursor position (or space if at end)
        final charAtCursor = positionInLine < line.length
            ? line[positionInLine]
            : ' ';

        _drawCursorAtPosition(
          canvas,
          cursorOffset,
          charAtCursor,
          positionInLine,
          cursorColor,
        );
        break;
      }

      charCount += lineLength;
      // Only add 1 for actual newline characters, not wrapped lines.
      // The newline (if any) lives at index `charCount` — i.e. the next
      // char to consume — not at the end of what we've already consumed,
      // so peek forward rather than checking endsWith on the prefix.
      if (i < lines.length - 1 &&
          charCount < _text.length &&
          _text[charCount] == '\n') {
        charCount++; // Account for the newline character
      }
    }
  }

  void _drawCursorAtPosition(
    TerminalCanvas canvas,
    Offset position,
    String charUnderCursor,
    int cursorPos,
    Color cursorColor,
  ) {
    switch (_cursorStyle) {
      case CursorStyle.block:
        canvas.drawText(
          position,
          charUnderCursor,
          style: _blockCursorStyle(cursorColor),
        );

      case CursorStyle.underline:
        // Draw the character with underline decoration
        final underlineStyle = TextStyle(
          color: _style?.color ?? Colors.white,
          backgroundColor: _style?.backgroundColor,
          decoration: TextDecoration.underline,
        );
        canvas.drawText(position, charUnderCursor, style: underlineStyle);

      case CursorStyle.blockOutline:
        canvas.drawText(
          position,
          charUnderCursor,
          style: _blockCursorStyle(cursorColor),
        );
    }
  }

  /// Picks the style for a filled-block cursor.
  ///
  /// When no [_cursorColor] was set explicitly, we let the terminal do the
  /// inversion: emit only `reverse: true` so [_blendStyle] preserves the
  /// underlying cell's fg/bg and SGR 7 swaps them at the terminal layer.
  /// This is what "the cursor inverts the cell it's over" actually means —
  /// the placeholder/text glyph stays visible inside the block with its
  /// own colors flipped, instead of being clobbered by a fixed pair.
  ///
  /// When the caller picked an explicit color, honor it as the background
  /// and derive the foreground from its perceived luminance so the glyph
  /// stays readable regardless of which color was chosen.
  TextStyle _blockCursorStyle(Color cursorColor) {
    if (_cursorColor == null) {
      return const TextStyle(reverse: true);
    }
    final fg = cursorColor.computeLuminance() > 0.5
        ? Colors.black
        : Colors.white;
    return TextStyle(color: fg, backgroundColor: cursorColor);
  }
}

/// Input decoration for text fields
class InputDecoration {
  const InputDecoration({
    this.hintText,
    this.labelText,
    this.helperText,
    this.errorText,
    this.prefixText,
    this.suffixText,
    this.counter,
    this.filled,
    this.fillColor,
    this.border,
    this.focusedBorder,
    this.errorBorder,
    this.contentPadding,
  });

  final String? hintText;
  final String? labelText;
  final String? helperText;
  final String? errorText;
  final String? prefixText;
  final String? suffixText;
  final Component? counter;
  final bool? filled;
  final Color? fillColor;
  final BoxBorder? border;
  final BoxBorder? focusedBorder;
  final BoxBorder? errorBorder;
  final EdgeInsets? contentPadding;
}

// TextAlign is now imported from text_layout_engine.dart

/// Cursor style options for the text field
enum CursorStyle {
  /// A filled block cursor (default terminal style)
  block,

  /// An underline cursor
  underline,

  /// An outlined block cursor
  blockOutline,
}

/// Type definitions
typedef ValueChanged<T> = void Function(T value);
