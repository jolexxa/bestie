import 'package:bestie_chat_view/src/view/details/change_text.dart';
import 'package:bestie_chat_view/src/view/details/detail_accent_theme.dart';
import 'package:bestie_chat_view/src/view/details/item_details.dart';
import 'package:bestie_chat_view/src/view/details/shell_call_view.dart';
import 'package:bestie_chat_view/src/view/details/tool_record_view.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// A step's first properties and its first content section cut to
/// [threadWindowRows], with a foot saying how much more there is.
@view
class CardPreview extends StatelessComponent {
  const CardPreview({required this.details, required this.agentId, super.key});

  final ItemDetails details;

  /// Whose timeline the step is on.
  final String agentId;

  /// Stands for the properties that did not fit.
  static const String more = '…';

  /// The foot of a clipped section, after the line count.
  static const String opens = 'lines · open ›';

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    final shell = details.shellCallId;
    final facts = details.properties.whereType<FactsSection>().firstOrNull;
    final content = details.content.firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (facts != null) ..._facts(facts, theme),
        if (shell != null)
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: ShellCallView.window(
              key: ValueKey(shell),
              toolCallId: shell,
              agentId: agentId,
              rows: threadWindowRows,
            ),
          )
        else if (content != null)
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: _section(content, theme),
          ),
      ],
    );
  }

  /// The first [previewRows] facts on a line each, then [more] for the rest.
  List<Component> _facts(FactsSection section, AppThemeData theme) => [
    for (final fact in section.facts.take(previewRows))
      Text(
        '${fact.label}: ${fact.value.split('\n').first}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: theme.textMuted),
      ),
    if (section.facts.length > previewRows)
      Text(more, style: TextStyle(color: theme.textFaint)),
  ];

  Component _section(DetailSection section, AppThemeData theme) =>
      switch (section) {
        FactsSection() => const SizedBox.shrink(),
        TextSection(:final text, :final accent) => _Window(
          text: text,
          color: accent == DetailAccent.normal
              ? theme.textMuted
              : accent.resolve(theme),
        ),
        LinksSection(:final links) => _Window(
          text: links.map((link) => link.title ?? link.url).join('\n'),
          color: theme.textMuted,
        ),
        final CreatedFileSection created => Text(
          createdSummary(created),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.heading(HeadingLevel.section),
        ),
        final DiffSection diff => _well(
          _record(
            diff,
            (text) => _Window(text: text, color: theme.textMuted, head: true),
          ),
          theme,
        ),
        final StoredOutputSection stored => _well(
          _record(
            stored,
            (text) => _Window(text: text, color: theme.textMuted),
          ),
          theme,
        ),
      };

  Component _well(Component child, AppThemeData theme) =>
      Well(color: theme.surfaceInspectorWell, child: child);

  Component _record(
    RecordSection section,
    Component Function(String text) render,
  ) => ToolRecordView(
    key: ValueKey(section.callId),
    toolCallId: section.callId,
    agentId: agentId,
    render: render,
  );
}

/// [threadWindowRows] lines of [text]: the last, or the first when [head],
/// and a foot when there are more.
class _Window extends StatelessComponent {
  const _Window({required this.text, required this.color, this.head = false});

  final String text;
  final Color color;
  final bool head;

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    final lines = text.trimRight().split('\n');
    final clipped = lines.length > threadWindowRows;
    final shown = !clipped
        ? lines
        : head
        ? lines.take(threadWindowRows)
        : lines.skip(lines.length - threadWindowRows);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          shown.join('\n'),
          maxLines: threadWindowRows,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: color),
        ),
        if (clipped)
          Text(
            '${lines.length} ${CardPreview.opens}',
            style: TextStyle(color: theme.textFaint),
          ),
      ],
    );
  }
}
