import 'dart:async';
import 'dart:io';

import 'package:best_text/src/collab/remote_cursor.dart';
import 'package:best_text/src/core/atomic_ranges.dart';
import 'package:best_text/src/core/change_set.dart';
import 'package:best_text/src/core/editing_ops.dart';
import 'package:best_text/src/core/editor_cell.dart';
import 'package:best_text/src/core/editor_document.dart';
import 'package:best_text/src/core/history.dart' hide Closed, Open;
import 'package:best_text/src/core/indent.dart';
import 'package:best_text/src/core/selection.dart';
import 'package:best_text/src/core/span.dart';
import 'package:best_text/src/core/string_rules.dart';
import 'package:best_text/src/core/word_rules.dart';
import 'package:best_text/src/decorations/decoration.dart';
import 'package:best_text/src/decorations/detection.dart';
import 'package:best_text/src/decorations/highlight_source.dart';
import 'package:best_text/src/decorations/popup_state.dart';
import 'package:best_text/src/decorations/regions.dart';
import 'package:best_text/src/decorations/resolver.dart';
import 'package:best_text/src/decorations/token_state.dart';
import 'package:best_text/src/decorations/tokenizer.dart';
import 'package:best_text/src/display/chip_map.dart';
import 'package:best_text/src/display/line_motion.dart';
import 'package:best_text/src/intent/editor_intent.dart';
import 'package:best_text/src/intent/editor_keymap.dart';
import 'package:best_text/src/intent/gestures.dart';
import 'package:best_text/src/view/editor_controller.dart';
import 'package:best_text/src/view/editor_decoration.dart';
import 'package:best_text/src/view/editor_snapshot.dart';
import 'package:best_text/src/view/editor_theme.dart';
import 'package:best_text/src/view/popup_host.dart';
import 'package:best_text/src/view/render_editor.dart';
import 'package:clock/clock.dart';
import 'package:nocterm/nocterm.dart';
import 'package:val_highlight/val_highlight.dart'
    show Grammar, LanguageRegistry;

/// The convention of the shell the host platform ships with.
WordJump get hostWordJump =>
    Platform.isWindows ? WordJump.startOfNextWord : WordJump.endOfWord;

/// A text editor: one line or many, with undo, mouse selection and
/// scrolling.
///
/// The text lives in [controller]; without one the editor keeps its own.
/// Keys reach the editor only while [focused]; [onKeyEvent] sees them first
/// and may claim them.
class Editor extends StatefulComponent {
  /// An editor over [controller].
  const Editor({
    super.key,
    this.controller,
    this.focused = false,
    this.onFocusChange,
    this.decoration,
    this.style,
    this.placeholder,
    this.placeholderStyle,
    this.readOnly = false,
    this.obscureText = false,
    this.obscuringCharacter = '•',
    this.maxLines = 1,
    this.maxLength,
    this.onChanged,
    this.onEditingComplete,
    this.onSubmitted,
    this.onPaste,
    this.onCopy,
    this.onKeyEvent,
    this.enabled = true,
    this.cursorColor,
    this.cursorShape = CursorShape.block,
    this.cursorBlinkRate,
    this.selectionColor,
    this.onSelectionColor,
    this.showCursor = true,
    this.width,
    this.height,
    this.wordJump,
    this.indent = const IndentPolicy.off(),
    this.scrollController,
    this.actor = Actor.user,
    this.clickInterval = const Duration(milliseconds: 400),
    this.resolvers = const [],
    this.grammar,
    this.languages,
    this.detector,
    this.theme = EditorTheme.plain,
    this.suggestDebounce = const Duration(milliseconds: 150),
    this.remoteCursors,
  }) : assert(maxLines == null || maxLines > 0, 'maxLines must be positive'),
       assert(
         !obscureText || maxLines == 1,
         'an obscured editor has one line',
       ),
       assert(maxLength == null || maxLength > 0, 'maxLength must be positive');

  /// The text and its history; the editor makes its own when null.
  final EditorController? controller;

  /// Whether keys reach the editor and the cursor shows.
  final bool focused;

  /// Told the editor wants focus, after a click while unfocused.
  final ValueChanged<bool>? onFocusChange;

  /// The frame around the text.
  final EditorDecoration? decoration;

  /// The style of the text.
  final TextStyle? style;

  /// Text shown while the editor is empty.
  final String? placeholder;

  /// The style of [placeholder].
  final TextStyle? placeholderStyle;

  /// Whether keys only move the cursor.
  final bool readOnly;

  /// Whether every code unit is drawn as [obscuringCharacter].
  final bool obscureText;

  /// What obscured text is drawn with.
  final String obscuringCharacter;

  /// The most rows shown at once; one makes a single-line editor and null
  /// shows every row.
  final int? maxLines;

  /// The most graphemes the text may hold.
  final int? maxLength;

  /// Told the new text after every change.
  final ValueChanged<String>? onChanged;

  /// Told when Enter is pressed, before [onSubmitted].
  final VoidCallback? onEditingComplete;

  /// Told the text when Enter is pressed.
  final ValueChanged<String>? onSubmitted;

  /// Sees pasted text, cleaned, and returns true to keep it out of the
  /// editor.
  final bool Function(String text)? onPaste;

  /// Receives text leaving the editor for the clipboard: a mouse drag that
  /// selected something, or a cut. Copies through the terminal when null.
  final ValueChanged<String>? onCopy;

  /// Sees every key first and returns true to claim it.
  final KeyEventHandler? onKeyEvent;

  /// Whether keys and pastes reach the editor.
  final bool enabled;

  /// The cursor's color; null inverts the cell under it.
  final Color? cursorColor;

  /// How the cursor is drawn.
  final CursorShape cursorShape;

  /// How often the cursor blinks, or null to hold it steady.
  final Duration? cursorBlinkRate;

  /// The fill behind selected text; the theme's selection color when null.
  final Color? selectionColor;

  /// The ink of selected text; the theme's ink on selection when null.
  final Color? onSelectionColor;

  /// Whether the cursor is drawn while focused.
  final bool showCursor;

  /// A fixed width in cells.
  final double? width;

  /// A fixed height in rows.
  final double? height;

  /// Where a forward word jump lands; the host shell's convention when null.
  final WordJump? wordJump;

  /// How Tab, Enter and Backspace treat indentation.
  final IndentPolicy indent;

  /// Scrolls the rows of a multiline editor; the editor keeps its own when
  /// null.
  final ScrollController? scrollController;

  /// Whose edits these are, for undo.
  final Actor actor;

  /// How close in time two presses must be to count as a double click.
  final Duration clickInterval;

  /// One resolver per sigil; their sigils are the ones that open tokens.
  final List<Resolver> resolvers;

  /// The grammar the whole text is highlighted with, or null for none.
  final Grammar? grammar;

  /// Where fenced languages inside [grammar] come from.
  final LanguageRegistry? languages;

  /// Detects the language of pasted text, colouring it as its own island;
  /// null leaves pastes plain.
  final Detector? detector;

  /// What decorations are painted with.
  final EditorTheme theme;

  /// How long typing must pause before a resolver is asked for suggestions.
  final Duration suggestDebounce;

  /// Other actors' cursors and selections, kept by an authority over the
  /// same controller.
  final RemoteCursors? remoteCursors;

  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  late EditorController _controller;
  late ScrollController _scroll;
  Timer? _blink;
  var _cursorVisible = true;
  var _renderedVersion = 0;
  ClickState _clicks = ClickState.initial;
  SelectionRange? _dragAnchor;
  int? _targetColumn;
  RenderEditor? _render;
  late ResolutionCache _cache;
  late Suggester _suggester;
  late Tokenizer _tokenizer;
  List<Token> _tokens = const [];
  Span? _underEdit;
  PopupState _popup = PopupState.initial;
  EditKind? _editing;
  HighlightSource? _highlight;
  RegionSource? _regions;
  var _regionVersion = 0;

  bool get _multiline => component.maxLines != 1;

  bool get _editable => component.enabled && !component.readOnly;

  EditingOps get _ops => EditingOps(
    words: WordRules(component.wordJump ?? hostWordJump),
    indent: component.indent,
    atoms: _atoms,
    maxLength: component.maxLength,
  );

  EditorKeymap get _keymap => EditorKeymap(
    multiline: _multiline,
    indent: component.indent,
    tokenMode: switch (_popup) {
      Open() => TokenMode.popup,
      Loading() || Closed() when _underEdit != null => TokenMode.draft,
      Loading() || Closed() => TokenMode.none,
    },
  );

  /// The token under edit, as the text reads now.
  Token? get _draft {
    final span = _underEdit;
    if (span == null) return null;
    for (final token in _tokens) {
      if (token.span == span) return token;
    }
    return null;
  }

  EditorDocument get _document => _controller.document;

  TokenSource get _tokenSource =>
      TokenSource(tokens: _tokens, cache: _cache, underEdit: _underEdit);

  AtomicRanges get _atoms => _tokenSource.atoms;

  @override
  void initState() {
    super.initState();
    _controller = component.controller ?? EditorController();
    _controller.addListener(_handleControllerChanged);
    _scroll = component.scrollController ?? ScrollController();
    _renderedVersion = _controller.version;
    _regionVersion = _controller.version;
    _attachResolvers();
    _attachHighlighting();
    component.remoteCursors?.addListener(_rebuild);
    _restartBlink();
  }

  /// Obscured text has no tokens: what is hidden cannot be a chip.
  void _attachResolvers() {
    _cache = ResolutionCache(component.resolvers)..addListener(_rebuild);
    _suggester = Suggester(
      component.resolvers,
      debounce: component.suggestDebounce,
      onResults: _handleSuggestions,
    );
    _tokenizer = Tokenizer(
      component.obscureText ? const [] : _cache.sigils.toList(),
    );
    _tokens = _tokenizer.tokenize(_controller.text);
    _underEdit = null;
    _popup = PopupState.initial;
  }

  void _handleSuggestions(String query, List<Suggestion> items) =>
      setState(() => _popup = _popup.on(ResultsArrived(query, items)));

  /// Follows the token under edit with the popup: a new query asks the
  /// resolver, no token closes the popup.
  void _syncPopup() {
    final draft = _draft;
    final next = _popup.on(
      QueryChanged(draft == null ? null : Suggester.queryOf(draft)),
    );
    if (draft == null) {
      _suggester.cancel();
    } else if (next is Loading && next != _popup) {
      _suggester.suggestFor(draft);
    }
    _popup = next;
  }

  void _attachHighlighting() {
    final grammar = component.grammar;
    _highlight = grammar == null
        ? null
        : HighlightSource(
            grammar: grammar,
            registry: component.languages,
            text: _controller.text,
          );
    final detector = component.detector;
    _regions = detector == null
        ? null
        : RegionSource(
            detector: detector,
            base: grammar,
            registry: component.languages,
          );
  }

  void _rebuild() => setState(() {});

  @override
  void didUpdateComponent(Editor oldComponent) {
    super.didUpdateComponent(oldComponent);
    if (!identical(component.controller, oldComponent.controller)) {
      _controller.removeListener(_handleControllerChanged);
      if (oldComponent.controller == null) _controller.dispose();
      _controller = component.controller ?? EditorController();
      _controller.addListener(_handleControllerChanged);
      _renderedVersion = _controller.version;
    }
    if (!identical(component.scrollController, oldComponent.scrollController)) {
      if (oldComponent.scrollController == null) _scroll.dispose();
      _scroll = component.scrollController ?? ScrollController();
    }
    if (!identical(component.resolvers, oldComponent.resolvers) ||
        component.obscureText != oldComponent.obscureText ||
        !identical(component.controller, oldComponent.controller)) {
      _cache.dispose();
      _suggester.dispose();
      _attachResolvers();
    }
    if (!identical(component.grammar, oldComponent.grammar) ||
        !identical(component.languages, oldComponent.languages) ||
        !identical(component.detector, oldComponent.detector) ||
        !identical(component.controller, oldComponent.controller)) {
      _attachHighlighting();
      _regionVersion = _controller.version;
    }
    if (!identical(component.remoteCursors, oldComponent.remoteCursors)) {
      oldComponent.remoteCursors?.removeListener(_rebuild);
      component.remoteCursors?.addListener(_rebuild);
    }
    if (component.focused != oldComponent.focused ||
        component.cursorBlinkRate != oldComponent.cursorBlinkRate ||
        component.showCursor != oldComponent.showCursor) {
      _restartBlink();
    }
  }

  @override
  void dispose() {
    _blink?.cancel();
    _cache.dispose();
    _suggester.dispose();
    component.remoteCursors?.removeListener(_rebuild);
    _controller.removeListener(_handleControllerChanged);
    if (component.controller == null) _controller.dispose();
    if (component.scrollController == null) _scroll.dispose();
    super.dispose();
  }

  void _handleControllerChanged() {
    _tokens = _tokenizer.tokenize(_controller.text);
    _underEdit = _tokenUnderEdit();
    _syncPopup();
    _highlight?.update(_controller.text);
    _followRegions();
    component.onChanged?.call(_controller.text);
    setState(() {});
  }

  /// The token the cursor is typing in: the one it sits in after a
  /// keystroke, or the one it was already in.
  Span? _tokenUnderEdit() {
    final selection = _controller.selection;
    if (!selection.isCollapsed) return null;
    final token = Tokenizer.tokenAt(_tokens, selection.main.head)?.span;
    return switch (_editing) {
      EditKind.typing || EditKind.deleting => token,
      EditKind.other || null => token == _underEdit ? _underEdit : null,
    };
  }

  void _followRegions() {
    final regions = _regions;
    if (regions == null) return;
    final changes = _controller.changesSince(_regionVersion);
    _regionVersion = _controller.version;
    if (changes == null) {
      regions.clear();
    } else {
      regions.mapThrough(changes, _controller.text);
    }
  }

  void _restartBlink() {
    _blink?.cancel();
    _blink = null;
    _cursorVisible = component.focused && component.showCursor;
    final rate = component.cursorBlinkRate;
    if (!_cursorVisible || rate == null) return;
    _blink = Timer.periodic(rate, (_) {
      setState(() => _cursorVisible = !_cursorVisible);
    });
  }

  bool _handleKeyEvent(KeyboardEvent event) {
    if (!component.enabled) return false;
    if (component.onKeyEvent?.call(event) ?? false) return true;
    final intent = _keymap.intentFor(event);
    if (intent == null) return false;
    _dispatch(intent);
    return true;
  }

  bool _handlePaste(String text) {
    if (!_editable) return false;
    if (cleanPaste(text, singleLine: !_multiline) case Pasted(:final text)) {
      final claimed = component.onPaste?.call(text) ?? false;
      if (!claimed) _pasteDetecting(text);
    }
    return true;
  }

  /// Inserts [text] and opens a detection region over it.
  void _pasteDetecting(String text) {
    final start = _document.selection.main.start;
    final before = _controller.version;
    _edit(_ops.insert(_document, text), EditKind.other);
    if (_controller.version == before) return;
    _regions?.open(Span(start, start + text.length), _controller.text);
  }

  void _dispatch(EditorIntent intent) {
    final keepsColumn = intent is MoveByLine || intent is MoveByPage;
    if (!keepsColumn) _targetColumn = null;
    switch (intent) {
      case InsertText(:final text):
        _edit(_ops.insert(_document, text), EditKind.typing);
      case InsertNewline():
        _edit(_ops.insertNewline(_document), EditKind.other);
      case Submit():
        component.onEditingComplete?.call();
        component.onSubmitted?.call(_controller.text);
      case DeleteBackward():
        if (!_unfurl(Direction.backward)) {
          _edit(_ops.deleteBackward(_document), EditKind.deleting);
        }
      case DeleteForward():
        if (!_unfurl(Direction.forward)) {
          _edit(_ops.deleteForward(_document), EditKind.deleting);
        }
      case DeleteWordBackward():
        _edit(_ops.deleteWordBackward(_document), EditKind.deleting);
      case DeleteWordForward():
        _edit(_ops.deleteWordForward(_document), EditKind.deleting);
      case MoveByGrapheme(:final direction, :final extend):
        _move(_ops.moveByGrapheme(_document, direction, extend: extend));
      case MoveByWord(:final direction, :final extend):
        _move(_ops.moveByWord(_document, direction, extend: extend));
      case MoveByLine(:final direction, :final extend):
        _moveRows(direction.sign, extend: extend);
      case MoveByPage(:final direction, :final extend):
        _moveRows(direction.sign * _renderEditor.viewportRows, extend: extend);
      case MoveToLineEdge(:final direction, :final extend):
        _move(_lines.moveToLineEdge(_document, direction, extend: extend));
      case MoveToDocumentEdge(:final direction, :final extend):
        _move(switch (direction) {
          Direction.backward => _ops.moveToDocumentStart(
            _document,
            extend: extend,
          ),
          Direction.forward => _ops.moveToDocumentEnd(
            _document,
            extend: extend,
          ),
        });
      case SelectAll():
        _move(_ops.selectAll(_document));
      case Cut():
        _cut();
      case Transpose():
        _edit(_ops.transpose(_document), EditKind.other);
      case Undo():
        if (_editable) _controller.undo(component.actor);
      case Redo():
        if (_editable) _controller.redo(component.actor);
      case Indent():
        _edit(_ops.indentSelection(_document), EditKind.other);
      case Outdent():
        _edit(_ops.outdentSelection(_document), EditKind.other);
      case AcceptToken():
        _underEdit = null;
        _syncPopup();
        _controller.history.cursorMoved();
        _rebuild();
      case MoveSuggestion(:final direction):
        _popup = _popup.on(MoveHighlight(direction));
        _rebuild();
      case AcceptSuggestion():
        _acceptSuggestion();
      case DismissPopup():
        _popup = _popup.on(const Dismiss());
        _suggester.cancel();
        _rebuild();
      case PlaceCursor(:final cell):
        _move(_ops.moveTo(_document, _offsetAt(cell), extend: false));
        _dragAnchor = _document.selection.main;
      case MoveHeadTo(:final cell):
        _move(_ops.moveTo(_document, _offsetAt(cell), extend: true));
        _dragAnchor = SelectionRange.cursor(_document.selection.main.anchor);
      case SelectAt(:final cell, :final granularity):
        final unit = _unitAt(cell, granularity);
        _move(_ops.moveTo(_document, unit.anchor, extend: false));
        _move(_ops.moveTo(_document, unit.head, extend: true));
        _dragAnchor = _document.selection.main;
      case ExtendSelectionTo(:final cell, :final granularity):
        _extendTo(cell, granularity);
      case EndDrag():
        _copySelection();
    }
  }

  /// The render object, which exists from the first build on.
  RenderEditor get _renderEditor => _render!;

  /// Selection over remote selections over chips over detected islands
  /// over the base grammar; obscured text shows its selection only.
  DecorationSource get _decorations => composeSources([
    if (!component.obscureText) ...[
      if (_highlight case final highlight?) highlight.decorationsIn,
      if (_regions case final regions?) regions.decorationsIn,
    ],
    _tokenSource.decorationsIn,
    if (component.remoteCursors case final cursors?) cursors.decorationsIn,
    selectionSource(_controller.selection),
  ]);

  LineMotion get _lines => LineMotion(_renderEditor.map);

  int _offsetAt(EditorCell cell) => _renderEditor.map.cellToOffset(cell);

  SelectionRange _unitAt(EditorCell cell, Granularity granularity) {
    final offset = _offsetAt(cell);
    return switch (granularity) {
      Granularity.grapheme => SelectionRange.cursor(
        _document.text.snapToGrapheme(offset, Bias.before),
      ),
      Granularity.word => WordRules.rangeAt(_document.text, offset),
      Granularity.paragraph => WordRules.paragraphAt(_document.text, offset),
    };
  }

  void _extendTo(EditorCell cell, Granularity granularity) {
    final unit = _unitAt(cell, granularity);
    final anchor = _dragAnchor ?? _document.selection.main;
    final forward = unit.end >= anchor.start;
    final extended = forward
        ? SelectionRange(anchor: anchor.start, head: unit.end)
        : SelectionRange(anchor: anchor.end, head: unit.start);
    _move(_ops.moveTo(_document, extended.anchor, extend: false));
    _move(_ops.moveTo(_document, extended.head, extend: true));
  }

  void _moveRows(int rows, {required bool extend}) {
    final render = _render;
    if (render == null) return;
    final column = _targetColumn ??= render.map
        .offsetToCell(_document.selection.main.head)
        .column;
    _move(
      _lines.moveByRows(_document, rows, targetColumn: column, extend: extend),
    );
  }

  void _edit(OpResult result, EditKind kind) {
    if (!_editable) return;
    _editing = kind;
    _controller.perform(result, actor: component.actor, kind: kind);
    _editing = null;
  }

  /// Replaces the draft's body with the highlighted suggestion and a space,
  /// so the token resolves as a chip and typing goes on after it.
  void _acceptSuggestion() {
    final draft = _draft;
    if (draft == null || _popup is! Open) return;
    final body = '${(_popup as Open).chosen.body} ';
    final from = draft.span.start + draft.sigil.character.length;
    final changes = ChangeSet.of(
      [Change(from: from, to: draft.span.end, insert: body)],
      _document.length,
    );
    _edit(
      Edited(
        changes: changes,
        selection: _document.selection
            .map(changes)
            .withMain(
              SelectionRange.cursor(from + body.length),
            ),
      ),
      EditKind.other,
    );
  }

  /// Opens the chip whose edge the cursor sits on for editing, when the
  /// cursor is at its end going backward or its start going forward.
  bool _unfurl(Direction direction) {
    if (!_editable) return false;
    final selection = _document.selection;
    if (!selection.isCollapsed) return false;
    final atom = _atoms.endingAt(selection.main.head, direction);
    if (atom == null) return false;
    _underEdit = atom;
    _syncPopup();
    _controller.history.cursorMoved();
    _rebuild();
    return true;
  }

  void _move(OpResult result) {
    if (result case Moved(:final selection)) _controller.selection = selection;
  }

  void _cut() {
    final text = _document.selectedText;
    if (text.isEmpty || !_editable) return;
    _edit(_ops.deleteSelection(_document), EditKind.other);
    _sendToClipboard(text);
  }

  void _copySelection() {
    final text = _document.selectedText;
    if (text.isEmpty || component.obscureText) return;
    _sendToClipboard(text);
  }

  void _sendToClipboard(String text) =>
      (component.onCopy ?? ClipboardManager.copy)(text);

  void _handleClick(ClickEvent event) {
    final transition = _clicks.on(event, interval: component.clickInterval);
    _clicks = transition.state;
    if (transition.intent case final intent?) _dispatch(intent);
    if (event is Press && !component.focused) {
      component.onFocusChange?.call(true);
    }
  }

  @override
  Component build(BuildContext context) {
    final theme = TuiTheme.of(context);
    final decoration = component.decoration ?? const EditorDecoration();
    final changes = _controller.changesSince(_renderedVersion);
    _renderedVersion = _controller.version;
    Component content = _EditorContent(
      snapshot: EditorSnapshot(
        text: _controller.text,
        selection: _controller.selection,
        multiline: _multiline,
        maxLines: component.maxLines,
        focused: component.focused,
        cursorVisible: _cursorVisible,
        cursorShape: component.cursorShape,
        selectionColor: component.selectionColor ?? theme.selection,
        onSelectionColor: component.onSelectionColor ?? theme.onSelection,
        placeholder: component.placeholder,
        style: component.style,
        placeholderStyle: component.placeholderStyle,
        cursorColor: component.cursorColor,
        obscuringCharacter: component.obscureText
            ? component.obscuringCharacter
            : null,
        decorations: _decorations,
        theme: component.theme,
        chips: ChipMap.fromTokens(_tokenSource, UnicodeWidth.graphemeWidth),
        remoteCursors: component.remoteCursors?.all ?? const [],
      ),
      changes: changes,
      scroll: _scroll,
      onClick: _handleClick,
      onRenderObjectCreated: (render) => _render = render,
    );
    if (decoration.isVisible) {
      content = Container(
        width: component.width,
        height: component.height ?? (component.maxLines ?? 1) + 2,
        padding:
            decoration.contentPadding ??
            const EdgeInsets.symmetric(horizontal: 1),
        decoration: BoxDecoration(
          border: component.focused
              ? decoration.focusedBorder ?? decoration.border
              : decoration.border,
          color: decoration.fillColor,
        ),
        child: content,
      );
    } else if (component.width != null || component.height != null) {
      content = SizedBox(
        width: component.width,
        height: component.height,
        child: content,
      );
    }
    return Focusable(
      focused: component.focused,
      onKeyEvent: _handleKeyEvent,
      onPaste: _handlePaste,
      child: _withPopup(content, padding: decoration.isVisible ? 1 : 0),
    );
  }

  /// [content] with the suggestion popup floating at the draft token's
  /// column, [padding] cells in from the content's left edge: above the
  /// editor when the screen has room there, else under the draft's row.
  Component _withPopup(Component content, {required int padding}) {
    final draft = _draft;
    final render = _render;
    if (_popup is! Open || draft == null || render == null) return content;
    final open = _popup as Open;
    final cell = render.map.offsetToCell(draft.span.start);
    final column = cell.column - render.firstColumn;
    final height = SuggestionPopup.heightFor(open);
    final roomAbove = globalPaintOffsetOf(render).dy >= height;
    final top = roomAbove ? -height : padding + cell.row - render.firstRow + 1;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        content,
        Positioned(
          left: (padding + column).toDouble(),
          top: top.toDouble(),
          child: SuggestionPopup(
            state: open,
            style: component.style,
            highlightStyle: TextStyle(
              color: component.onSelectionColor,
              backgroundColor: component.selectionColor,
              reverse: component.selectionColor == null,
            ),
          ),
        ),
      ],
    );
  }
}

/// A direction as a step of one.
extension on Direction {
  int get sign => this == Direction.backward ? -1 : 1;
}

class _EditorContent extends SingleChildRenderObjectComponent {
  const _EditorContent({
    required this.snapshot,
    required this.changes,
    required this.scroll,
    required this.onClick,
    required this.onRenderObjectCreated,
  });

  final EditorSnapshot snapshot;
  final ChangeSet? changes;
  final ScrollController scroll;
  final void Function(ClickEvent event) onClick;
  final void Function(RenderEditor render) onRenderObjectCreated;

  @override
  RenderObject createRenderObject(BuildContext context) {
    final render = RenderEditor(
      snapshot: snapshot,
      scroll: scroll,
      onClick: onClick,
      clock: clock,
    );
    onRenderObjectCreated(render);
    return render;
  }

  @override
  void updateRenderObject(BuildContext context, RenderEditor renderObject) {
    renderObject
      ..scroll = scroll
      ..update(snapshot, changes: changes);
  }
}
