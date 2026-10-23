import 'package:bestie_chat_view/src/view/components/timeline_roles.dart';
import 'package:bestie_chat_view/src/view/components/timeline_row.dart';
import 'package:bestie_chat_view/src/view/inspector/thread_card_frame.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// The prompt or reply a thread is read from: who said it and its first
/// two lines, with a caret while it is still being written.
@view
class ExcerptCardView extends StatelessComponent {
  const ExcerptCardView({
    required this.message,
    required this.cursored,
    required this.barred,
    this.onTap,
    this.onActivate,
    super.key,
  });

  final MessageTimelineItem message;
  final bool cursored;
  final bool barred;
  final VoidCallback? onTap;
  final VoidCallback? onActivate;

  /// Rows of the message shown.
  static const int lines = 2;

  /// Follows text still being written.
  static const String caret = '▍';

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    final role = message.timelineRole ?? TimelineRole.system;
    return ThreadCardFrame(
      cursored: cursored,
      barred: barred,
      onTap: onTap,
      onActivate: onActivate,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            role.label,
            style: TextStyle(
              color: role.ink(theme),
              fontWeight: FontWeight.bold,
            ),
          ),
          RichText(
            maxLines: lines,
            overflow: TextOverflow.ellipsis,
            text: TextSpan(
              children: [
                TextSpan(
                  text: message.text,
                  style: TextStyle(color: theme.textSecondary),
                ),
                if (message.running)
                  TextSpan(
                    text: caret,
                    style: TextStyle(color: theme.textFaint),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
