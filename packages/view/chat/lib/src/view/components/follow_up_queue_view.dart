import 'dart:math' as math;

import 'package:agent_repository/agent_repository.dart' show FollowUpQueueState;
import 'package:bestie_chat_view/src/state/chat_logic.dart';
import 'package:bestie_chat_view/src/view/components/activity_stub_row.dart';
import 'package:bestie_chat_view/src/view/components/timeline_roles.dart';
import 'package:bestie_chat_view/src/view/components/tool_label.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// Most rows the draft takes; a longer one is cut short on its last row.
const int draftRowsMax = 2;

/// The first [rows] lines of [draft], the last marked with [labelEllipsis]
/// when lines were left out.
List<String> clampDraft(String draft, {required int rows}) {
  final lines = draft.split('\n');
  if (lines.length <= rows) return lines;
  final shown = lines.take(rows).toList();
  shown[rows - 1] = '${shown[rows - 1]}$labelEllipsis';
  return shown;
}

/// The rows a queue's items ask for, which the screen caps.
extension FollowUpQueueRows on FollowUpQueueState {
  /// Rows the draft takes: one per line, up to [draftRowsMax].
  int get draftRows => switch (draft) {
    null => 0,
    final draft => math.min(draftRowsMax, '\n'.allMatches(draft).length + 1),
  };

  /// The reports that show at [height].
  List<DeliveredJobReport> reportsShown(HeightClass height) =>
      height == HeightClass.short && draft != null ? const [] : reports;

  /// Rows the whole queue asks for at [height].
  int rowCount(HeightClass height) => reportsShown(height).length + draftRows;
}

/// Follow-up queue shown near the chat input.
@view
class FollowUpQueueView extends StatefulComponent {
  const FollowUpQueueView({
    required this.state,
    required this.column,
    required this.rows,
    super.key,
  });

  /// The glyph every queued row rides.
  static const String railGlyph = '╎';

  /// The glyph the rail ends in on the top row.
  static const String capGlyph = '▴';

  /// The glyph a report leads with: it is waiting to go in.
  static const String queuedGlyph = '◌';

  static const KeyHint edit = KeyHint('↑', 'Edit');

  final ChatState state;
  final ChatColumn column;

  /// Rows the queue gets; the screen's drop order decides.
  final int rows;

  @override
  State<FollowUpQueueView> createState() => _FollowUpQueueViewState();
}

class _FollowUpQueueViewState extends State<FollowUpQueueView> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  ChatColumn get column => component.column;

  @override
  Component build(BuildContext context) {
    final queue = component.state.followUps;
    final rows = component.rows;
    if (rows <= 0 || queue.isEmpty) return const SizedBox.shrink();
    final theme = AppTheme.of(context);
    final height = SizeClass.of(context).height;
    final draftRows = math.min(queue.draftRows, rows);
    final reportRows = rows - draftRows;
    final reports = queue.reportsShown(height);
    return Stack(
      children: [
        Positioned(
          left: column.barColumn.toDouble(),
          top: 0,
          width: 1,
          height: rows.toDouble(),
          child: _rail(theme, rows),
        ),
        if (reportRows > 0)
          Positioned(
            left: column.contentLeft.toDouble(),
            top: 0,
            width: column.measure.toDouble(),
            height: reportRows.toDouble(),
            child: _reports(theme, reports, rows: reportRows),
          ),
        if (queue.draft case final draft? when draftRows > 0)
          Positioned(
            left: 0,
            top: reportRows.toDouble(),
            right: 0,
            height: draftRows.toDouble(),
            child: _draft(theme, draft, rows: draftRows),
          ),
      ],
    );
  }

  Component _rail(AppThemeData theme, int rows) => Column(
    children: [
      Text(
        FollowUpQueueView.capGlyph,
        style: TextStyle(color: theme.textFaint),
      ),
      for (var row = 1; row < rows; row++)
        Text(
          FollowUpQueueView.railGlyph,
          style: TextStyle(color: theme.borderStrong),
        ),
    ],
  );

  /// The newest reports in the [rows] above the draft, scrolling only once
  /// they overflow.
  Component _reports(
    AppThemeData theme,
    List<DeliveredJobReport> reports, {
    required int rows,
  }) {
    final items = [for (final report in reports) _report(theme, report)];
    if (reports.length <= rows) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: items,
      );
    }
    _showNewest();
    return AppScrollbar(
      controller: _scrollController,
      thumbVisibility: true,
      child: SingleChildScrollView(
        controller: _scrollController,
        child: Padding(
          padding: const EdgeInsets.only(right: 1),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: items,
          ),
        ),
      ),
    );
  }

  void _showNewest() {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scrollController.scrollToEnd();
    });
  }

  Component _report(AppThemeData theme, DeliveredJobReport report) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        FollowUpQueueView.queuedGlyph,
        style: TextStyle(color: theme.textFaint),
      ),
      const SizedBox(width: 1),
      Expanded(
        child: ActivityStubRow(
          accent: report.succeeded ? theme.success.text : theme.danger.text,
          glyph: report.succeeded ? '✓' : '✗',
          label: ActivityLabel(
            report.labelSpans,
            literal: theme.textFaint,
            value: theme.textFaint,
          ),
        ),
      ),
    ],
  );

  /// The draft beside a faint `YOU`, placed as the input places its own,
  /// cut to [rows] rows with the edit hint right-aligned on the last.
  Component _draft(AppThemeData theme, String draft, {required int rows}) {
    final label = TimelineRole.user.label;
    final labelWidth = UnicodeWidth.stringWidth(label);
    final faint = TextStyle(color: theme.textFaint);
    final labelLeft = column.hanging
        ? column.labelRight - labelWidth
        : column.contentLeft;
    final textLeft = column.hanging
        ? column.contentLeft
        : column.contentLeft + labelWidth + labelGap;
    final hintWidth = FollowUpQueueView.edit.width;
    final textWidth = math.max(
      0,
      column.contentRight - textLeft - hintWidth - labelGap,
    );
    return Stack(
      children: [
        Positioned(
          left: labelLeft.toDouble(),
          top: 0,
          child: Text(
            label,
            style: faint.copyWith(fontWeight: FontWeight.bold),
          ),
        ),
        for (final (row, line) in clampDraft(draft, rows: rows).indexed)
          Positioned(
            left: textLeft.toDouble(),
            top: row.toDouble(),
            width: textWidth.toDouble(),
            height: 1,
            child: Text(
              fitLabel([
                LabelSpan(line, SpanRole.literal),
              ], textWidth).map((span) => span.text).join(),
              style: faint,
            ),
          ),
        Positioned(
          left: (column.contentRight - hintWidth).toDouble(),
          top: (rows - 1).toDouble(),
          width: hintWidth.toDouble(),
          height: 1,
          child: const KeyHintLine([FollowUpQueueView.edit]),
        ),
      ],
    );
  }
}
