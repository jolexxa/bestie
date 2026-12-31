import 'package:characters/characters.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart' show UnicodeWidth;
import 'package:tool_protocol/tool_protocol.dart';

part 'tool_label.mapper.dart';

/// Whether a label span is fixed template text or an interpolated argument.
/// The view colors [literal] by call status and dims [value].
enum SpanRole { literal, value }

/// A styled fragment of a rendered tool-activity label.
@model
@MappableClass()
class LabelSpan with LabelSpanMappable {
  const LabelSpan(this.text, this.role);

  final String text;
  final SpanRole role;
}

/// Interpolates a denormalized label [template] against a tool call's [args],
/// yielding styled spans. Literal text becomes [SpanRole.literal] spans; each
/// `${arg}` / `${arg:modifier}` substitution becomes a [SpanRole.value] span.
/// Missing args drop out and surrounding whitespace is trimmed, so an absent
/// optional argument leaves a clean label.
///
/// Modifiers: `basename`, `host`, `quoted`, `truncate`, `lower`.
List<LabelSpan> interpolateLabel(String template, Map<String, Object?> args) {
  final spans = <LabelSpan>[];
  var cursor = 0;
  for (final match in labelPlaceholder.allMatches(template)) {
    if (match.start > cursor) {
      spans.add(
        LabelSpan(template.substring(cursor, match.start), SpanRole.literal),
      );
    }
    final value = resolveLabelArgument(
      args[match.group(1)],
      match.group(2),
      name: match.group(1),
    );
    if (value.isNotEmpty) spans.add(LabelSpan(value, SpanRole.value));
    cursor = match.end;
  }
  if (cursor < template.length) {
    spans.add(LabelSpan(template.substring(cursor), SpanRole.literal));
  }
  return _trimEnds(spans);
}

/// Marks a label the row was too narrow to finish.
const String labelEllipsis = '…';

/// The leading [spans] that fit across [columns] terminal cells, with the one
/// that runs out cut short and marked with [labelEllipsis].
///
/// Measured and cut here rather than left to the text layout, which breaks on
/// a word boundary before it truncates: a label whose argument is one long
/// token — a command, a URL — would lose the whole argument instead of its
/// tail, which is the part a reader is least likely to need.
List<LabelSpan> fitLabel(List<LabelSpan> spans, int columns) {
  final fitted = <LabelSpan>[];
  var left = columns;
  for (final span in spans) {
    if (left <= 0) break;
    final width = UnicodeWidth.stringWidth(span.text);
    if (width <= left) {
      fitted.add(span);
      left -= width;
      continue;
    }
    fitted.add(LabelSpan(_cut(span.text, left), span.role));
    break;
  }
  return fitted;
}

/// [text] cut to the last grapheme that leaves room for the ellipsis.
String _cut(String text, int columns) {
  final room = columns - UnicodeWidth.stringWidth(labelEllipsis);
  final head = StringBuffer();
  var used = 0;
  for (final grapheme in text.characters) {
    final width = UnicodeWidth.graphemeWidth(grapheme);
    if (used + width > room) break;
    head.write(grapheme);
    used += width;
  }
  return '$head$labelEllipsis';
}

/// The label spans a tool-call row renders.
extension StubLabel on TimelineItem {
  List<LabelSpan>? get stubLabel => switch (this) {
    final ToolActivityTimelineItem item => item.labelSpans,
    final BackgroundJobTimelineItem item => item.job.labelSpans,
    final JobReportTimelineItem item => item.report.labelSpans,
    final AgentMessageTimelineItem item => item.message.spokenLabelSpans,
    _ => null,
  };
}

extension AgentMessageLabel on AgentMessage {
  /// What the message is and who sent it, for where nothing else names the
  /// sender.
  List<LabelSpan> get labelSpans => [
    LabelSpan(switch (body) {
      TextBody() => 'Message from ',
      SettledBody(outcome: RunFinished()) => 'Agent finished: ',
      SettledBody(outcome: RunFailed()) => 'Agent failed: ',
      SettledBody(outcome: RunStopped()) => 'Agent stopped: ',
    }, SpanRole.literal),
    LabelSpan(name, SpanRole.value),
  ];

  /// The message's first line, or how the run ended, for a row whose speaker
  /// label names the sender.
  List<LabelSpan> get spokenLabelSpans => [
    switch (body) {
      TextBody(:final text) => LabelSpan(
        text.trim().split('\n').first,
        SpanRole.value,
      ),
      SettledBody(outcome: RunFinished()) => const LabelSpan(
        'Finished',
        SpanRole.literal,
      ),
      SettledBody(outcome: RunFailed()) => const LabelSpan(
        'Failed',
        SpanRole.literal,
      ),
      SettledBody(outcome: RunStopped()) => const LabelSpan(
        'Stopped',
        SpanRole.literal,
      ),
    },
  ];
}

extension ToolActivityLabel on ToolActivityTimelineItem {
  List<LabelSpan> get labelSpans {
    final template = labelTemplate;
    if (template == null || template.isEmpty) {
      return [LabelSpan(toolCall.name, SpanRole.literal)];
    }
    return interpolateLabel(template, toolCall.arguments);
  }
}

/// The label spans a settled-job report row renders, from the label stamped
/// on it at delivery.
extension JobReportLabel on DeliveredJobReport {
  List<LabelSpan> get labelSpans => labelTemplate.isEmpty
      ? [LabelSpan(toolName, SpanRole.literal)]
      : interpolateLabel(labelTemplate, labelArguments);
}

/// The label spans a running-job row renders, from the label stamped on it
/// when its call was handed back.
extension JobRunningInBackgroundLabel on JobRunningInBackground {
  List<LabelSpan> get labelSpans => labelTemplate.isEmpty
      ? [LabelSpan(toolName, SpanRole.literal)]
      : interpolateLabel(labelTemplate, labelArguments);
}

List<LabelSpan> _trimEnds(List<LabelSpan> spans) {
  if (spans.isEmpty) return spans;
  spans[0] = LabelSpan(spans.first.text.trimLeft(), spans.first.role);
  final last = spans.length - 1;
  spans[last] = LabelSpan(spans[last].text.trimRight(), spans[last].role);
  return spans.where((s) => s.text.isNotEmpty).toList();
}
