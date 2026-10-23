import 'package:bestie_chat_view/src/view/components/chat_input_row.dart';
import 'package:bestie_chat_view/src/view/components/mascot_status_indicator.dart';
import 'package:bestie_chat_view/src/view/components/timeline_roles.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// Builds the input on the chat's [column], fitted by [fit].
typedef ComposerBuilder =
    Component Function(ChatColumn column, ChatInputFit fit);

/// The on-screen chat experience.
@view
class ChatPane extends StatelessComponent {
  const ChatPane({
    required this.rows,
    required this.timeline,
    required this.composer,
    this.queue,
    this.mascot,
    this.zone,
    super.key,
  });

  /// The screen's rows as fitted; every part but the top bar is this pane's.
  final DropLayout<ScreenPart> rows;

  final Component Function(ChatColumn column) timeline;
  final ComposerBuilder composer;

  /// What is waiting for the model.
  final Component Function(ChatColumn column)? queue;

  /// Stands beside the input, [MascotStatusIndicator.width] cells wide, when
  /// it fits.
  final Component? mascot;

  final Component? zone;

  @override
  Component build(BuildContext context) {
    final sidePadding = SizeClass.of(context).width.sidePadding;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.toInt();
        final column = chatColumn(
          width: width - scrollbarWidth - ScrollableShell.railInset,
          sidePadding: sidePadding,
          labelWidth: SpanRoleLabel.width,
        );
        final inputRows = rows.extentOf(ScreenPart.input) ?? 0;
        final mascot = this.mascot;
        final fit = ChatInputFit.of(
          column: column,
          rightEdge: width - sidePadding,
          rows: inputRows,
          mascotWidth: mascot == null ? null : MascotStatusIndicator.width,
        );
        final zone = this.zone;
        final queue = this.queue;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (rows.shows(ScreenPart.topGap)) const SizedBox(height: 1),
            if ((rows.extentOf(ScreenPart.timeline) ?? 0) > 0)
              Expanded(child: timeline(column)),
            if (queue != null && rows.shows(ScreenPart.queue))
              SizedBox(
                height: rows.extentOf(ScreenPart.queue)!.toDouble(),
                child: queue(column),
              ),
            if (rows.shows(ScreenPart.inputGap)) const SizedBox(height: 1),
            if (rows.shows(ScreenPart.input))
              SizedBox(
                height: inputRows.toDouble(),
                child: Stack(
                  children: [
                    Positioned.fill(child: composer(column, fit)),
                    if (mascot != null && fit.mascot)
                      Positioned(
                        top: 0,
                        right: sidePadding.toDouble(),
                        child: mascot,
                      ),
                  ],
                ),
              ),
            if (zone != null && rows.shows(ScreenPart.zoneHeader)) ...[
              if (rows.shows(ScreenPart.zoneGap)) const SizedBox(height: 1),
              SizedBox(
                height:
                    ((rows.extentOf(ScreenPart.zoneHeader) ?? 0) +
                            (rows.extentOf(ScreenPart.zone) ?? 0))
                        .toDouble(),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: sidePadding.toDouble(),
                  ),
                  child: zone,
                ),
              ),
            ],
            if (rows.shows(ScreenPart.statusGap)) const SizedBox(height: 1),
          ],
        );
      },
    );
  }
}
