import 'dart:async';

import 'package:bestie_chat_view/src/view/details/change_text.dart';
import 'package:bestie_chat_view/src/view/details/detail_accent_theme.dart';
import 'package:bestie_chat_view/src/view/details/detail_section_rule.dart';
import 'package:bestie_chat_view/src/view/details/item_details.dart';
import 'package:bestie_chat_view/src/view/details/item_details_mapping.dart';
import 'package:bestie_chat_view/src/view/details/shell_call_view.dart';
import 'package:bestie_chat_view/src/view/details/tool_record_view.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/legacy.dart';
import 'package:blocterm/blocterm.dart';
import 'package:clock/clock.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:markdown_highlighted/markdown_highlighted.dart';
import 'package:nocterm/nocterm.dart' hide MarkdownStyleSheet, MarkdownText;
import 'package:platform_repository/platform_repository.dart';

/// One face of the row under the selection cursor — either its `{ }` inputs or
/// its Details output, chosen by [tab]. Each face is a pinned tab in the
/// workspace, so the pane draws exactly one of them.
@view
class MessageDetailsPane extends StatefulComponent {
  const MessageDetailsPane({
    required this.selected,
    required this.agentId,
    this.tab = DetailsTab.details,
    this.view = DetailsView.full,
    super.key,
  });

  /// The timeline item currently parked under the selection cursor.
  final TimelineItem? selected;

  /// Whose timeline [selected] is on.
  final String agentId;

  /// Which face of [selected] to draw — its inputs or its output.
  final DetailsTab tab;

  /// How much of [selected] the Details face shows — the whole record, or
  /// only what the model received.
  final DetailsView view;

  @override
  State<MessageDetailsPane> createState() => _MessageDetailsPaneState();
}

class _MessageDetailsPaneState extends State<MessageDetailsPane>
    with RunningClock {
  /// The body's scroll. On the Details tab an item that is streaming text opens
  /// at its tail and follows it as it grows; anything else parks at the top.
  final AutoScrollController _controller = AutoScrollController();

  @override
  void initState() {
    super.initState();
    _reset();
    _syncClock();
  }

  @override
  void didUpdateComponent(MessageDetailsPane oldComponent) {
    super.didUpdateComponent(oldComponent);
    if (component.selected?.id != oldComponent.selected?.id ||
        component.view != oldComponent.view) {
      _reset();
    }
    _syncClock();
  }

  ItemDetails? get _details => component.selected?.detailsFor(component.view);

  void _syncClock() => syncRunningClock(running: _details?.live ?? false);

  void _reset() {
    if (component.tab == DetailsTab.details && _streams) {
      _controller.enableAutoScroll();
    } else {
      _controller
        ..scrollToStart()
        ..disableAutoScroll();
    }
  }

  bool get _streams =>
      _details?.content.any(
        (section) => section is TextSection && section.streaming,
      ) ??
      false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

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
      child: details == null
          ? _nothingSelected(theme)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header(details, theme),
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

  Component _nothingSelected(AppThemeData theme) => Center(
    child: Column(
      children: [
        Text(
          'Pick a message to read it here.',
          style: TextStyle(color: theme.muted),
        ),
      ],
    ),
  );

  /// Badge, name, and the readings — the glance answer to "who is telling me
  /// this, what is it, and how did it go", above whichever tab is shown.
  Component _header(ItemDetails details, AppThemeData theme) {
    final accent = details.accent.resolve(theme);
    return Padding(
      padding: const EdgeInsets.only(
        left: detailRailInset,
        top: 1,
        bottom: 1,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RichText(
            text: TextSpan(
              children: [
                TextSpan(
                  text: _provenanceLabel(details.provenance),
                  style: TextStyle(
                    color: _provenanceAccent(details.provenance).resolve(theme),
                  ),
                ),
                const TextSpan(text: ' '),
                if (details.glyph case final glyph?) ...[
                  TextSpan(
                    text: glyph,
                    style: TextStyle(color: accent),
                  ),
                  const TextSpan(text: ' '),
                ],
                TextSpan(
                  text: details.title,
                  style: TextStyle(
                    color: accent,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (details.subtitle case final subtitle?) ...[
                  const TextSpan(text: ' '),
                  TextSpan(
                    text: subtitle,
                    style: TextStyle(color: theme.muted),
                  ),
                ],
              ],
            ),
          ),
          if (details.measurements.isNotEmpty)
            Text(
              [
                for (final m in details.measurements) m.displayAt(clock.now()),
              ].join('  '),
              style: TextStyle(color: theme.muted),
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

  /// Every section is a stack of full-width rows with a blank line under it.
  Component _block(List<Component> children) => Padding(
    padding: const EdgeInsets.only(bottom: 1),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );

  /// Content set in from the rail its heading rule starts at.
  Component _railed(Component child) => Padding(
    padding: const EdgeInsets.only(left: detailRailInset),
    child: child,
  );

  Color _bodyColor(DetailAccent accent, AppThemeData theme) =>
      accent == DetailAccent.normal ? theme.muted : accent.resolve(theme);

  Component _section(
    DetailSection section,
    AppThemeData theme,
  ) => switch (section) {
    FactsSection(:final facts) => _block([
      DetailTable(
        rows: [
          for (final fact in facts)
            DetailRowData(
              fact.label,
              fact.value,
              color: _bodyColor(fact.accent, theme),
            ),
        ],
      ),
    ]),
    TextSection(:final text, :final label, :final accent, :final streaming) =>
      _block([
        if (label != null) DetailSectionRule(label),
        _railed(
          MarkdownView(
            text,
            theme: MarkdownTheme(
              paragraphStyle: TextStyle(color: _bodyColor(accent, theme)),
            ),
            streaming: streaming,
          ),
        ),
      ]),
    LinksSection(:final links, :final label) => _block([
      DetailSectionRule(label),
      for (final link in links)
        _railed(
          Row(
            children: [
              Expanded(
                child: Text(
                  link.title == null ? link.url : '${link.title} (${link.url})',
                  style: TextStyle(color: theme.muted),
                ),
              ),
            ],
          ),
        ),
    ]),
    final CreatedFileSection created => _block([
      DetailSectionRule(createdSummary(created)),
      _railed(
        _record(
          created,
          (text) =>
              CodeView(text, language: inferLanguageFromPath(created.path)),
        ),
      ),
    ]),
    final DiffSection diff => _block([
      DetailSectionRule(diffSummary(diff)),
      _railed(_record(diff, DiffView.new)),
    ]),
    final StoredOutputSection stored => _block([
      DetailSectionRule(stored.summary.isEmpty ? 'Output' : stored.summary),
      _railed(
        _record(
          stored,
          (text) => MarkdownView(
            text,
            theme: MarkdownTheme(
              paragraphStyle: TextStyle(color: theme.muted),
            ),
          ),
        ),
      ),
    ]),
  };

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

String _provenanceLabel(Provenance provenance) => switch (provenance) {
  Provenance.you => 'you',
  Provenance.model => 'model',
  Provenance.tool => 'tool',
  Provenance.harness => 'harness',
};

DetailAccent _provenanceAccent(Provenance provenance) => switch (provenance) {
  Provenance.you => DetailAccent.success,
  Provenance.model => DetailAccent.emphasis,
  Provenance.tool => DetailAccent.running,
  Provenance.harness => DetailAccent.muted,
};
