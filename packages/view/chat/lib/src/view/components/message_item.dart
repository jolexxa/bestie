import 'package:bestie_ui/bestie_ui.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:markdown_highlighted/markdown_highlighted.dart';
import 'package:nocterm/nocterm.dart' hide MarkdownStyleSheet, MarkdownText;

/// The text of a [MessageTimelineItem], for the chat column.
@view
class MessageItem extends StatelessComponent {
  const MessageItem({required this.item, super.key});

  final MessageTimelineItem item;

  /// What a message with nothing in it reads as.
  static const String empty = '(no content)';

  @override
  Component build(BuildContext context) {
    final children = <Component>[];

    // Contiguous paragraph runs must rejoin verbatim before markdown
    // rendering.
    final paragraph = StringBuffer();
    void flushParagraph() {
      if (paragraph.isEmpty) return;
      children.add(_markdownRow(paragraph.toString()));
      paragraph.clear();
    }

    for (final block in item.blocks) {
      if (block is TranscriptParagraphBlock) {
        paragraph.write(block.text);
      } else {
        flushParagraph();
      }
    }
    flushParagraph();

    if (children.isEmpty) {
      children.add(_mutedRow(empty, AppTheme.of(context)));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }

  Component _markdownRow(String text) {
    return Row(
      children: [
        Expanded(child: MarkdownView(text, streaming: item.running)),
      ],
    );
  }

  Component _mutedRow(String text, AppThemeData theme) {
    return Row(
      children: [
        Expanded(
          child: Text(text, style: TextStyle(color: theme.textMuted)),
        ),
      ],
    );
  }
}
