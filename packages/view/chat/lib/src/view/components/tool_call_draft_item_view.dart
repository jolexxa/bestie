import 'package:bestie_chat_view/src/view/components/activity_stub_row.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// The tool call the model is still writing, as the tail of the chat list:
/// dots flowing across the row where the call's own row will land once it
/// is whole.
@view
class ToolCallDraftItemView extends StatelessComponent {
  const ToolCallDraftItemView(this.item, {this.onStop, super.key});

  final ToolCallDraftTimelineItem item;

  /// Stops the turn the call is being written in, or null when it cannot
  /// be stopped.
  final VoidCallback? onStop;

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    return ActivityStubRow(
      accent: theme.textMuted,
      glyph: '·',
      label: FlowingDots(color: theme.accent.text),
      trailing: switch (onStop) {
        final stop? => StopButton(onStop: stop),
        null => null,
      },
    );
  }
}
