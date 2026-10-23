import 'dart:async';

import 'package:bestie_chat_view/src/view/details/back_link.dart';
import 'package:bestie_chat_view/src/view/details/change_text.dart';
import 'package:bestie_chat_view/src/view/details/detail_accent_theme.dart';
import 'package:bestie_chat_view/src/view/details/item_details.dart';
import 'package:bestie_chat_view/src/view/details/item_details_mapping.dart';
import 'package:bestie_chat_view/src/view/details/shell_call_view.dart';
import 'package:bestie_chat_view/src/view/details/summary_card.dart';
import 'package:bestie_chat_view/src/view/details/tool_record_view.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:blocterm/blocterm.dart';
import 'package:clock/clock.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:markdown_highlighted/markdown_highlighted.dart';
import 'package:nocterm/nocterm.dart' hide MarkdownStyleSheet, MarkdownText;
import 'package:platform_repository/platform_repository.dart';

/// One face of the row the inspector reads — either its `{ }` inputs or its
/// Details output, chosen by [tab]. Each face is a pinned tab in the
/// workspace, so the pane draws exactly one of them.
@view
class MessageDetailsPane extends StatefulComponent {
  const MessageDetailsPane({
    required this.selected,
    required this.agentId,
    this.controller,
    this.tab = DetailsTab.details,
    this.view = DetailsView.normal,
    this.focused = false,
    this.back,
    this.backCursored = false,
    this.onToggleDebug,
    super.key,
  });

  /// The timeline item the inspector reads.
  final TimelineItem selected;

  /// Whose timeline [selected] is on.
  final String agentId;

  /// The body's scroll, or the pane's own when null. Streaming text opens
  /// at its tail and follows it; anything else parks at the top.
  final AutoScrollController? controller;

  /// Whether the pane has the keys: the card lights.
  final bool focused;

  /// Climbs back to the thread the row was opened from, or null when it was
  /// picked from the chat.
  final VoidCallback? back;

  /// Whether the cursor rests on the way back.
  final bool backCursored;

  /// Which face of [selected] to draw — its inputs or its output.
  final DetailsTab tab;

  /// How much of [selected] the Details face shows — the whole record, or
  /// only what the model received.
  final DetailsView view;

  /// Flips [view] from the card's Dbg switch.
  final VoidCallback? onToggleDebug;

  @override
  State<MessageDetailsPane> createState() => _MessageDetailsPaneState();
}

class _MessageDetailsPaneState extends State<MessageDetailsPane>
    with RunningClock {
  late final AutoScrollController _controller =
      component.controller ?? AutoScrollController();

  @override
  void initState() {
    super.initState();
    _reset();
    _syncClock();
  }

  @override
  void dispose() {
    if (component.controller == null) _controller.dispose();
    super.dispose();
  }

  @override
  void didUpdateComponent(MessageDetailsPane oldComponent) {
    super.didUpdateComponent(oldComponent);
    if (component.selected.id != oldComponent.selected.id ||
        component.view != oldComponent.view) {
      _reset();
    }
    _syncClock();
  }

  ItemDetails get _details => component.selected.details.seenIn(component.view);

  void _syncClock() => syncRunningClock(running: _details.live);

  void _reset() {
    if (component.tab == DetailsTab.details && _streams) {
      _controller.enableAutoScroll();
    } else {
      _controller
        ..scrollToStart()
        ..disableAutoScroll();
    }
  }

  bool get _streams => _details.content.any(
    (section) => section is TextSection && section.streaming,
  );

  void _copyToClipboard(String text) {
    unawaited(
      RepositoryProvider.of<OSPlatformRepository>(
        context,
      ).copyToClipboard(text),
    );
  }

  @override
  Component build(BuildContext context) {
    final theme = AppTheme.of(context);
    final details = _details;
    return Container(
      color: theme.surfaceInspector,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (component.back case final back?)
            BackLink(cursored: component.backCursored, onTap: back),
          SummaryCard(
            details: details,
            debug: component.view == DetailsView.debug,
            now: clock.now(),
            onToggleDebug: component.onToggleDebug,
            showsDebugSwitch: component.tab == DetailsTab.details,
            focused: component.focused,
          ),
          Expanded(
            child: switch (component.tab) {
              DetailsTab.properties => _propertiesBody(details, theme),
              DetailsTab.details => _detailsBody(details, theme),
            },
          ),
        ],
      ),
    );
  }

  /// The `{ }` tab: the inputs behind the row, drawn as scrolling fact tables.
  Component _propertiesBody(ItemDetails details, AppThemeData theme) {
    final rows = [
      for (final section in details.properties) _section(section, theme),
    ];
    return ScrollableListShell(
      controller: _controller,
      background: theme.surfaceInspector,
      itemCount: rows.length,
      cacheExtent: 20,
      enableSelection: true,
      onSelectionCompleted: _copyToClipboard,
      showRailWhenEmpty: false,
      itemBuilder: (context, index) => rows[index],
    );
  }

  /// The Details tab: a full-pane terminal when the row ran a shell, else its
  /// output text (and any sources) flowing in a scroll.
  Component _detailsBody(ItemDetails details, AppThemeData theme) {
    final content = details.content;
    final callId = details.shellCallId;
    if (callId == null) return _flowing(content, theme);
    return LayoutBuilder(
      builder: (context, _) => ShellCallView(
        // The call id is the shell's address, so it is also the view's key.
        key: ValueKey(callId),
        toolCallId: callId,
        agentId: component.agentId,
        fallback: content.isEmpty ? null : _flowing(content, theme),
      ),
    );
  }

  /// A scroll of text/links rows that follows streaming text to its tail.
  Component _flowing(List<DetailSection> sections, AppThemeData theme) {
    final rows = [for (final section in sections) _section(section, theme)];
    return ScrollableListShell(
      controller: _controller,
      background: theme.surfaceInspector,
      itemCount: rows.length,
      cacheExtent: 20,
      enableSelection: true,
      onSelectionCompleted: _copyToClipboard,
      showRailWhenEmpty: false,
      itemBuilder: (context, index) => rows[index],
    );
  }

  /// A section: full-width rows set in from the pane edge and the
  /// scrollbar, with a blank line under it.
  Component _block(List<Component> children) => Padding(
    padding: EdgeInsets.only(
      left: insetPadding.toDouble(),
      right: insetPadding.toDouble(),
      bottom: 1,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );

  /// A section's run-in heading and the blank row under it.
  List<Component> _heading(String label, AppThemeData theme) => [
    Text(label, style: theme.heading(HeadingLevel.section)),
    const SizedBox(height: 1),
  ];

  Color _bodyColor(DetailAccent accent, AppThemeData theme) =>
      accent == DetailAccent.normal ? theme.textMuted : accent.resolve(theme);

  Component _section(
    DetailSection section,
    AppThemeData theme,
  ) => switch (section) {
    FactsSection(:final facts) => _block([
      DetailTable(
        rows: [
          for (final fact in facts) DetailRowData(fact.label, fact.value),
        ],
      ),
    ]),
    TextSection(
      :final text,
      :final label,
      :final accent,
      :final streaming,
      :final form,
    ) =>
      _block([
        if (label != null) ..._heading(label, theme),
        switch (form) {
          TextForm.prose => MarkdownView(
            text,
            theme: MarkdownTheme(
              paragraphStyle: TextStyle(color: _bodyColor(accent, theme)),
            ),
            streaming: streaming,
          ),
          TextForm.verbatim => _well(
            Text(text, style: TextStyle(color: _bodyColor(accent, theme))),
            theme,
          ),
          TextForm.source => Text(
            text,
            style: TextStyle(color: _bodyColor(accent, theme)),
          ),
        },
      ]),
    LinksSection(:final links, :final label) => _block([
      ..._heading(label, theme),
      for (final link in links)
        Row(
          children: [
            Expanded(
              child: Text(
                link.title == null ? link.url : '${link.title} (${link.url})',
                style: TextStyle(color: theme.textMuted),
              ),
            ),
          ],
        ),
    ]),
    final CreatedFileSection created => _block([
      ..._heading(createdSummary(created), theme),
      _well(
        _record(
          created,
          (text) =>
              CodeView(text, language: inferLanguageFromPath(created.path)),
        ),
        theme,
      ),
    ]),
    final DiffSection diff => _block([
      ..._heading(diffSummary(diff), theme),
      _well(_record(diff, DiffView.new), theme),
    ]),
    final StoredOutputSection stored => _block([
      ..._heading(
        stored.summary.isEmpty ? 'Output' : stored.summary,
        theme,
      ),
      _well(
        _record(
          stored,
          (text) => Text(text, style: TextStyle(color: theme.textMuted)),
        ),
        theme,
      ),
    ]),
  };

  /// Verbatim [child] set in the pane's well.
  Component _well(Component child, AppThemeData theme) =>
      Well(color: theme.surfaceInspectorWell, child: child);

  /// The record behind [section], read back and drawn through [render].
  Component _record(
    RecordSection section,
    Component Function(String text) render,
  ) => ToolRecordView(
    key: ValueKey(section.callId),
    toolCallId: section.callId,
    agentId: component.agentId,
    render: render,
  );
}
