import 'package:bestie_chat_view/src/view/components/tool_label.dart';
import 'package:bestie_chat_view/src/view/details/activity_badge.dart';
import 'package:bestie_chat_view/src/view/details/item_details.dart';
import 'package:bestie_chat_view/src/view/details/row_fact.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:shell_use_case/shell_use_case.dart' show bashName;
import 'package:tool_protocol/tool_protocol.dart'
    show
        Contribution,
        CreatedFileContribution,
        DiffContribution,
        ExitContribution,
        RecordContribution,
        StoredOutputContribution;

/// Builds the details view of a timeline item. Pure — no theme, repositories,
/// or clock — through fixed slots, so a new kind of row inherits the layout.
extension TimelineItemDetails on TimelineItem {
  /// The whole record behind this row, carrying its raw form when it has one.
  ItemDetails get details => _record.withRaw(_rawText);

  /// The raw text behind this row, or null when it reads the same either way.
  List<DetailSection>? get _rawText => switch (this) {
    final MessageTimelineItem item => [
      if (item.reasoning case final reasoning?)
        _source(reasoning.text, label: _reasoningLabel(reasoning)),
      if (item.text.isNotEmpty) _source(item.text, streaming: item.running),
    ],
    final ReasoningStubTimelineItem item => [
      _source(item.text, streaming: item.running),
    ],
    ToolActivityTimelineItem(:final result) => [
      if (result != null) _verbatim(result.modelText),
    ],
    BackgroundJobTimelineItem(:final settled) => [
      if (settled != null) _verbatim(composeJobReportText([settled])),
    ],
    JobReportTimelineItem(:final report) => [
      _verbatim(composeJobReportText([report])),
    ],
    AgentMessageTimelineItem(:final message) => [
      _verbatim(composeAgentMessageText([message])),
    ],
    CompactionMarkerTimelineItem(:final modelText, :final running) => [
      _verbatim(modelText, streaming: running),
    ],
    ToolCallDraftTimelineItem() ||
    ModelCardTimelineItem() ||
    NoticeTimelineItem() => null,
  };

  ItemDetails get _record {
    final badge = ActivityBadge.fromTimelineItem(this);
    return switch (this) {
      final MessageTimelineItem item &&
          MessageTimelineItem(text: '', reasoning: final reasoning?) =>
        _thought(item, reasoning),
      final MessageTimelineItem item => _message(item),
      final ReasoningStubTimelineItem item => _reasoning(item, badge),
      final ToolCallDraftTimelineItem item => _toolCallDraft(item, badge),
      final ToolActivityTimelineItem item => _tool(item, badge),
      final BackgroundJobTimelineItem item => _backgroundJob(item, badge),
      final JobReportTimelineItem item => _jobReport(item, badge),
      final AgentMessageTimelineItem item => _agentMessage(item, badge),
      final CompactionMarkerTimelineItem item => _compaction(item),
      final ModelCardTimelineItem item => _modelCard(item),
      final NoticeTimelineItem item => _notice(item),
    };
  }
}

/// Text drawn exactly as it came.
TextSection _verbatim(
  String text, {
  String? label,
  bool streaming = false,
}) => TextSection(
  text,
  label: label,
  streaming: streaming,
  form: TextForm.verbatim,
);

/// Prose's markdown, drawn as written.
TextSection _source(
  String text, {
  String? label,
  bool streaming = false,
}) => TextSection(
  text,
  label: label,
  streaming: streaming,
  form: TextForm.source,
);

/// The display name of a chat row's sender.
extension RoleSenderLabel on Role {
  String get senderLabel => switch (this) {
    Role.user => 'You',
    Role.assistant => 'Bestie',
    Role.system || Role.tool => 'System',
  };
}

DetailAccent _roleAccent(Role role) => switch (role) {
  Role.user => DetailAccent.success,
  Role.assistant => DetailAccent.emphasis,
  Role.system || Role.tool => DetailAccent.emphasis,
};

/// When the item landed: the last fact, first to go.
Measurement _at(DateTime timestamp) =>
    Measurement(value: timestamp.as12HourTime, label: 'at');

/// How long the run took, what it cost, then when it landed — the cost
/// facts declared empty until known, so the card keeps its final width from
/// the first frame. While [running] the duration counts up from when the
/// run began.
List<Measurement> _costed(
  DateTime timestamp,
  BlockStat? stat, {
  required bool running,
}) => [
  if (stat != null) ...[
    if (running)
      Measurement.running(stat.startedAt)
    else
      _elapsed(stat.elapsedMs > 0 ? stat.elapsedMs : null),
    ..._cost(stat),
  ],
  _at(timestamp),
];

/// A finished run's duration, or a hole until it is known.
Measurement _elapsed(int? elapsedMs) =>
    Measurement.elapsed(elapsedMs?.asDuration);

/// What the model spent producing a block.
List<Measurement> _cost(BlockStat stat) => [
  Measurement(value: stat.tokenCount?.toString(), unit: 'tok'),
  Measurement(value: stat.tokensPerSecond?.toStringAsFixed(1), unit: 'tok/s'),
];

ItemDetails _message(MessageTimelineItem item) => ItemDetails(
  title: item.role.senderLabel,
  accent: _roleAccent(item.role),
  measurements: _costed(
    item.timestamp,
    item.blocks.map((block) => block.stat).merged,
    running: item.running,
  ),
  content: [
    if (item.reasoning case final reasoning?)
      TextSection(reasoning.text, label: _reasoningLabel(reasoning)),
    if (item.text.isNotEmpty) TextSection(item.text, streaming: item.running),
  ],
);

/// A message that is only a thought reads as the reasoning it is.
ItemDetails _thought(MessageTimelineItem item, Reasoning reasoning) =>
    ItemDetails(
      title: '',
      accent: DetailAccent.muted,
      pill: _thinking(running: item.running),
      measurements: _costed(
        item.timestamp,
        reasoning.stat,
        running: item.running,
      ),
      content: [TextSection(reasoning.text, streaming: item.running)],
    );

/// Reasoning's pill, which says all there is to say about it: reasoning
/// while the model thinks, a muted `✓ reasoned` once it has.
SummaryPill _thinking({required bool running}) => running
    ? const RunningPill('reasoning')
    : const ToolPill(glyph: '✓', name: 'reasoned');

/// A message's reasoning heading: how long the model thought.
String _reasoningLabel(Reasoning reasoning) =>
    (reasoning.stat?.elapsedMs ?? 0).asReasoning;

ItemDetails _reasoning(ReasoningStubTimelineItem item, ActivityBadge? badge) =>
    ItemDetails(
      title: '',
      accent: badge?.accent ?? DetailAccent.muted,
      pill: _thinking(running: item.running),
      measurements: _costed(
        item.timestamp,
        item.stat,
        running: item.running,
      ),
      content: [TextSection(item.text, streaming: item.running)],
    );

ItemDetails _toolCallDraft(
  ToolCallDraftTimelineItem item,
  ActivityBadge? badge,
) => ItemDetails(
  title: 'Tool call',
  accent: badge?.accent ?? DetailAccent.running,
  pill: const RunningPill('drafting'),
  measurements: [_at(item.timestamp)],
);

ItemDetails _tool(ToolActivityTimelineItem item, ActivityBadge? badge) {
  final result = item.result;
  final contribution = result?.contribution;
  final callId = item.toolCall.id;
  final record = switch (contribution) {
    final RecordContribution record => _record(record, callId),
    _ => null,
  };
  return ItemDetails(
    title: _title(item.labelSpans),
    accent: badge?.accent ?? DetailAccent.normal,
    pill: _toolPill(badge, item.toolCall.name),
    measurements: [
      if (item.running)
        Measurement.running(item.stat.endedAt)
      else
        _elapsed(result?.elapsedMs),
      ?_exit(contribution),
      _at(item.timestamp),
    ],
    content: [
      ?switch (result) {
        ToolCallFailed(:final modelText) => TextSection(
          modelText,
          label: 'Error',
          accent: DetailAccent.error,
          form: TextForm.verbatim,
        ),
        ToolCallCanceled(:final modelText) => TextSection(
          modelText,
          label: 'Interrupted',
          form: TextForm.verbatim,
        ),
        ToolCallSucceeded(:final modelText) => switch (record) {
          final StoredOutputSection stored => stored,
          _ => TextSection(
            modelText,
            label: 'Output',
            form: TextForm.verbatim,
          ),
        },
        null => null,
      },
      if (record is! StoredOutputSection) ?record,
      ?_sources(contribution),
    ],
    shellCallId: _shellCallId(item.toolCall.name, callId),
    properties: [?_arguments(item.toolCall.arguments)],
  );
}

/// [callId] when [toolName] is the one tool that runs a shell.
String? _shellCallId(String toolName, String callId) =>
    toolName == bashName ? callId : null;

ItemDetails _backgroundJob(
  BackgroundJobTimelineItem item,
  ActivityBadge? badge,
) {
  final settled = item.settled;
  return ItemDetails(
    title: _title(item.job.labelSpans),
    accent: badge?.accent ?? DetailAccent.running,
    pill: _toolPill(badge, item.job.toolName),
    measurements: [?_exit(settled?.contribution), _at(item.timestamp)],
    content: [
      if (settled == null)
        const TextSection('Still running.')
      else
        _report(settled.body, succeeded: settled.succeeded),
    ],
    shellCallId: _shellCallId(item.job.toolName, item.job.callId),
    properties: [?_arguments(item.job.labelArguments)],
  );
}

ItemDetails _jobReport(JobReportTimelineItem item, ActivityBadge? badge) {
  final report = item.report;
  return ItemDetails(
    title: _title(report.labelSpans),
    accent: badge?.accent ?? DetailAccent.normal,
    pill: _toolPill(badge, report.toolName),
    measurements: [?_exit(report.contribution), _at(item.timestamp)],
    content: [_report(report.body, succeeded: report.succeeded)],
    properties: [?_arguments(report.labelArguments)],
  );
}

ItemDetails _agentMessage(
  AgentMessageTimelineItem item,
  ActivityBadge? badge,
) {
  final message = item.message;
  return ItemDetails(
    title: _title(message.labelSpans),
    accent: badge?.accent ?? DetailAccent.normal,
    measurements: [_at(item.timestamp)],
    properties: [
      FactsSection([DetailFact('from', message.from)]),
    ],
    content: [TextSection(message.body.text, label: 'Message')],
  );
}

/// The report body a settled job and its later report both show, muted when it
/// went well and flagged when it did not.
TextSection _report(String body, {required bool succeeded}) => TextSection(
  body,
  label: 'Report',
  accent: succeeded ? DetailAccent.muted : DetailAccent.error,
);

/// A call's row label as one line of plain text.
String _title(List<LabelSpan> spans) => spans.map((span) => span.text).join();

/// The pill a call or job wears: its row's glyph and the tool's name.
ToolPill? _toolPill(ActivityBadge? badge, String toolName) => switch (badge) {
  ActivityBadge(:final glyph) => ToolPill(glyph: glyph, name: toolName),
  null => null,
};

/// What the call was asked to do, flattened so a nested payload reads as a
/// table rather than one key with an unreadable value.
FactsSection? _arguments(Map<String, Object?> arguments) {
  if (arguments.isEmpty) return null;
  final facts = <DetailFact>[];
  _flatten(arguments, '', facts);
  return facts.isEmpty ? null : FactsSection(facts);
}

/// Walks [value] into a flat list of facts: a nested map dots its keys onto the
/// path, a list indexes its items, and a leaf lands as one labelled row.
void _flatten(Object? value, String label, List<DetailFact> into) {
  switch (value) {
    case final Map<Object?, Object?> map when map.isNotEmpty:
      map.forEach((key, child) => _flatten(child, _join(label, '$key'), into));
    case final Iterable<Object?> items when items.isNotEmpty:
      for (final (index, item) in items.indexed) {
        _flatten(item, '$label[$index]', into);
      }
    default:
      into.add(DetailFact(label, _leafText(value)));
  }
}

/// Joins a key onto a dotted path, dropping the dot at the root.
String _join(String path, String key) => path.isEmpty ? key : '$path.$key';

/// A single argument value drawn for a reader — [Map]s and [Iterable]s never
/// reach here, so an empty one prints as itself rather than vanishing.
String _leafText(Object? value) => switch (value) {
  null => '',
  final String text => text,
  final Map<Object?, Object?> _ => '{}',
  final Iterable<Object?> _ => '[]',
  _ => '$value',
};

ItemDetails _compaction(CompactionMarkerTimelineItem item) => ItemDetails(
  title: 'Compaction memory',
  accent: DetailAccent.emphasis,
  measurements: [_at(item.timestamp)],
  properties: [
    FactsSection([
      DetailFact('folded', '${item.tokensBefore.withCommas} tok'),
    ]),
  ],
  content: [
    if (item.summaryReasoning.isNotEmpty)
      TextSection(
        item.summaryReasoning,
        label: 'Reasoning',
        streaming: item.running,
      ),
    TextSection(item.summary, label: 'Summary', streaming: item.running),
  ],
);

ItemDetails _modelCard(ModelCardTimelineItem item) {
  final card = item.card;
  return ItemDetails(
    title: card.displayName,
    accent: DetailAccent.emphasis,
    measurements: [_at(item.timestamp)],
    properties: [
      FactsSection([
        DetailFact('model', card.modelId),
        DetailFact('provider', card.provider),
        DetailFact('context', card.contextSize.withCommas),
      ]),
    ],
  );
}

ItemDetails _notice(NoticeTimelineItem item) => ItemDetails(
  title: 'System',
  accent: DetailAccent.emphasis,
  measurements: [_at(item.timestamp)],
  content: [TextSection(item.text)],
);

/// How the process behind the call ended, when one was recorded.
Measurement? _exit(Contribution? contribution) => switch (contribution) {
  ExitContribution(:final status) => Measurement(value: status.text),
  _ => null,
};

/// Where a stored body was drawn from, or null when it credits nothing.
LinksSection? _sources(Contribution? contribution) => switch (contribution) {
  StoredOutputContribution(:final sources) when sources.isNotEmpty =>
    LinksSection([
      for (final source in sources)
        DetailLink(url: source.url, title: source.title),
    ]),
  _ => null,
};

/// What the call left at its output path, read back from its record.
RecordSection _record(RecordContribution contribution, String callId) =>
    switch (contribution) {
      CreatedFileContribution(:final path, :final lines, :final chars) =>
        CreatedFileSection(
          callId: callId,
          path: path,
          lines: lines,
          chars: chars,
        ),
      DiffContribution(
        :final path,
        :final lines,
        :final added,
        :final removed,
      ) =>
        DiffSection(
          callId: callId,
          path: path,
          lines: lines,
          added: added,
          removed: removed,
        ),
      StoredOutputContribution(:final summary, :final lines, :final chars) =>
        StoredOutputSection(
          callId: callId,
          summary: summary,
          lines: lines,
          chars: chars,
        ),
    };
