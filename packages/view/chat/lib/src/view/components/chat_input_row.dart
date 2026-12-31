import 'dart:async';
import 'dart:math' as math;

import 'package:best_text/best_text.dart';
import 'package:bestie_chat_view/src/state/agents_zone/agents_zone_logic.dart';
import 'package:bestie_chat_view/src/state/chat_logic.dart';
import 'package:bestie_chat_view/src/view/components/timeline_roles.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:blocterm/blocterm.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';
import 'package:pl_detection/pl_detection.dart';
import 'package:platform_repository/platform_repository.dart';
import 'package:val_highlight/val_highlight.dart';

/// The parts of the input's row, in layout order; the label and the mascot
/// each carry their gap to the field.
enum _InputPart { label, field, mascot }

/// How the input gives way as its row narrows.
@model
final class ChatInputFit {
  /// Fits the input on [column] with [rows] rows to draw in. A mascot
  /// [mascotWidth] cells wide may stand beside the field, its right edge at
  /// [rightEdge]; none may when [mascotWidth] is null.
  factory ChatInputFit.of({
    required ChatColumn column,
    required int rightEdge,
    required int rows,
    int? mascotWidth,
  }) {
    final runIn = !column.hanging;
    final labelWidth = UnicodeWidth.stringWidth(ChatInputRow.label);
    final fieldIdeal = math.max(
      inputFieldMin,
      column.measure - (runIn ? labelWidth + labelGap : 0),
    );
    final room =
        math.max(column.contentRight, mascotWidth == null ? 0 : rightEdge) -
        column.contentLeft;
    final layout = DropOrder<_InputPart>(
      parts: [
        if (runIn) DropPart(_InputPart.label, ideal: labelWidth + labelGap),
        DropPart(
          _InputPart.field,
          ideal: fieldIdeal,
          min: inputFieldMin,
        ),
        if (mascotWidth != null)
          DropPart(_InputPart.mascot, ideal: mascotGap + mascotWidth),
      ],
      steps: [
        const DropStep.remove(_InputPart.mascot),
        if (rows > 1) const DropStep.remove(_InputPart.label),
      ],
    ).fit(room);
    final labelAbove = runIn && !layout.shows(_InputPart.label);
    final fieldLeft = runIn && !labelAbove
        ? column.contentLeft + labelWidth + labelGap
        : column.contentLeft;
    return ChatInputFit._(
      mascot: layout.shows(_InputPart.mascot),
      labelAbove: labelAbove,
      fieldLeft: fieldLeft,
      fieldWidth: math.max(
        0,
        math.min(
          layout.extentOf(_InputPart.field)!,
          column.contentRight - fieldLeft,
        ),
      ),
    );
  }

  const ChatInputFit._({
    required this.mascot,
    required this.labelAbove,
    required this.fieldLeft,
    required this.fieldWidth,
  });

  /// Whether the mascot shows beside the field.
  final bool mascot;

  /// Whether the label takes a row of its own above the field.
  final bool labelAbove;

  /// The field's first cell.
  final int fieldLeft;

  /// Cells the field gets.
  final int fieldWidth;
}

/// The message field: `YOU` on the chat's label column, the text on its
/// content column.
@view
class ChatInputRow extends StatelessComponent {
  const ChatInputRow({
    required this.textController,
    required this.state,
    required this.column,
    required this.fit,
    required this.scrollController,
    required this.languages,
    required this.detector,
    required this.onSubmitted,
    required this.onEnterZone,
    required this.onRecallDraft,
    required this.focused,
    required this.rows,
    super.key,
  });

  /// The label the input wears.
  static const String label = SpanRoleLabel.userLabel;

  /// What an empty input says.
  static const String placeholder = 'Message bestie…';

  final EditorController textController;
  final ChatState state;
  final ChatColumn column;
  final ChatInputFit fit;

  /// Scrolls the rows of the field once the text outgrows them.
  final ScrollController scrollController;

  /// The grammars the field highlights with; it is markdown throughout.
  final LanguageRegistry languages;

  /// Colours pasted code by the language it locks on.
  final Detector detector;

  final VoidCallback onSubmitted;

  /// Invoked when ↓ is pressed at the end of the text and subagents exist —
  /// hands pseudo-focus to the subagent zone.
  final VoidCallback onEnterZone;

  /// Invoked when the user recalls their queued message.
  final VoidCallback onRecallDraft;

  /// Whether keystrokes reach the field: the page is on screen and the chat
  /// has the keys.
  final bool focused;

  /// Rows the input takes; the screen's drop order decides.
  final int rows;

  void _copy(OSPlatformRepository platform, String text) {
    unawaited(platform.copyToClipboard(text));
    textController.selection = Selection.cursor(
      textController.selection.main.head,
    );
  }

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    final labelText = Text(
      label,
      style: TextStyle(color: theme.textFaint, fontWeight: FontWeight.bold),
    );
    final labelLeft = column.hanging
        ? column.labelRight - UnicodeWidth.stringWidth(label)
        : column.contentLeft;
    final fieldRows = fit.labelAbove ? rows - 1 : rows;
    final field = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!fit.labelAbove) ...[
          SizedBox(width: labelLeft.toDouble()),
          labelText,
        ],
        SizedBox(
          width:
              (fit.fieldLeft -
                      (fit.labelAbove
                          ? 0
                          : labelLeft + UnicodeWidth.stringWidth(label)))
                  .toDouble(),
        ),
        SizedBox(
          width: fit.fieldWidth.toDouble(),
          height: fieldRows.toDouble(),
          child: _field(context, theme, fieldRows),
        ),
      ],
    );
    if (!fit.labelAbove) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.only(left: labelLeft.toDouble()),
          child: labelText,
        ),
        field,
      ],
    );
  }

  Component _field(BuildContext context, AppThemeData theme, int fieldRows) {
    final platform = RepositoryProvider.of<OSPlatformRepository>(context);
    return AppScrollbar(
      controller: scrollController,
      thumbVisibility: true,
      showRailWhenEmpty: false,
      child: Padding(
        padding: EdgeInsets.only(right: ScrollableShell.railInset.toDouble()),
        child: Editor(
          controller: textController,
          scrollController: scrollController,
          focused: focused,
          style: TextStyle(color: theme.text),
          maxLines: null,
          grammar: languages.lookup('markdown'),
          languages: languages,
          detector: detector,
          theme: theme.editor,
          placeholder: state.placeholder,
          placeholderStyle: TextStyle(
            color: theme.textFaint,
            fontStyle: FontStyle.italic,
          ),
          onCopy: (text) => _copy(platform, text),
          onSubmitted: (_) => onSubmitted(),
          onKeyEvent: (event) {
            // A selected rich timeline item, or the focused zone, takes keys
            // before the text does.
            if (SelectionInputHost.of(context).tryHandle(event)) {
              return true;
            }
            if (_shouldRecallDraft(event)) {
              onRecallDraft();
              return true;
            }
            // ↓ at the end of the text hands focus to the zone, while it
            // shows, instead of moving the cursor.
            if (_shouldEnterZone(event)) {
              onEnterZone();
              return true;
            }
            if (InputActions.dispatch(context, event)) return true;
            return false;
          },
        ),
      ),
    );
  }

  /// True when a recall input should pull the queued draft back.
  bool _shouldRecallDraft(KeyboardEvent event) =>
      state.followUps.draft != null &&
      textController.text.isEmpty &&
      event.matches(LogicalKey.arrowUp);

  /// True when an input should enter the agents zone: it shows, doesn't
  /// have focus yet, and the cursor sits at the end of the text.
  bool _shouldEnterZone(KeyboardEvent event) {
    final zone = state.zone;
    if (zone is! ZoneIdle || !zone.shown) return false;
    if (!event.matches(LogicalKey.arrowDown)) return false;
    final selection = textController.selection;
    return selection.isCollapsed &&
        selection.main.head >= textController.text.length;
  }
}
