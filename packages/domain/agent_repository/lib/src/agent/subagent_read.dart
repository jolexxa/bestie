import 'package:agent_repository/src/agent/agent_watch.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:tool_protocol/tool_protocol.dart'
    show estimatedCharactersPerToken;

/// One unit of a subagent read: what a page may stop between, and the cursor
/// naming it.
@model
final class SubagentReadBlock {
  const SubagentReadBlock.visible(this.cursor, this.text) : tokens = 0;

  /// [block] read as [text], costed against the runtime's own count when it
  /// recorded one.
  SubagentReadBlock.fromTranscriptBlock(TranscriptBlock block, this.text)
    : cursor = block.id.value.uuid,
      tokens =
          block.stat?.tokenCount ?? text.length ~/ estimatedCharactersPerToken;

  /// The persisted block id, in the string form a follow-up read passes back.
  final String cursor;

  final String text;

  /// What this block costs to read.
  final int tokens;
}

/// What reading a subagent produced.
sealed class SubagentRead {
  const SubagentRead();
}

/// A page of output, and the cursor the next one resumes from.
@model
final class SubagentReadPage extends SubagentRead {
  const SubagentReadPage({
    required this.text,
    required this.next,
    required this.remaining,
    this.activity,
  });

  final String text;

  /// What a follow-up read resumes after; null once nothing is left.
  final String? next;

  /// Blocks this page did not reach.
  final int remaining;

  final String? activity;
}

/// The subagent is still working, so it has nothing settled to read.
@model
final class SubagentReadBusy extends SubagentRead {
  const SubagentReadBusy({this.activity});
  final String? activity;
}

/// No subagent by that name ran in this conversation.
@model
final class SubagentReadUnknown extends SubagentRead {
  const SubagentReadUnknown();
}

/// There is nothing at or after where the read started.
@model
final class SubagentReadEnd extends SubagentRead {
  const SubagentReadEnd();
}

/// The supplied cursor names no block of this view.
@model
final class SubagentReadCursorLost extends SubagentRead {
  const SubagentReadCursorLost();
}

/// The next block alone is wider than the whole allowance.
@model
final class SubagentReadBlockTooWide extends SubagentRead {
  const SubagentReadBlockTooWide(this.chars);

  final int chars;
}

/// A subagent's output as blocks a read walks: what the reader may see, and
/// where a page may stop.
@model
final class SubagentReadView {
  const SubagentReadView(this.blocks, {this.origin});

  /// A cursor counts immutable projected blocks from a specific history
  /// generation. Appending a message leaves every earlier cursor valid.
  factory SubagentReadView.visible(
    List<ConversationEntry> entries, {
    required String scope,
  }) {
    final blocks = <SubagentReadBlock>[];
    void append(String label, String body) {
      if (body.trim().isEmpty) return;
      var offset = 0;
      while (offset < body.length) {
        var end = (offset + 512).clamp(0, body.length);
        // Keep both halves of a UTF-16 surrogate pair in the same page.
        if (end < body.length && body.codeUnitAt(end - 1) & 0xfc00 == 0xd800) {
          end--;
        }
        blocks.add(
          SubagentReadBlock.visible(
            '$scope.${blocks.length + 1}',
            '[$label] ${body.substring(offset, end)}',
          ),
        );
        offset = end;
      }
    }

    for (final row in entries) {
      switch (row) {
        case MessageEntry(:final entry):
          for (final block in entry.blocks) {
            switch (block) {
              case TranscriptParagraphBlock(:final text)
                  when entry.role == Role.user:
                append('YOU', text);
              case TranscriptParagraphBlock(:final text)
                  when entry.role == Role.assistant:
                append(primaryAgentName, text);
              case TranscriptToolCallResponseBlock(:final response):
                append(response.toolName, toolOutcome(response));
              default:
                break;
            }
          }
        case AgentMessageEntry(:final messages):
          for (final message in messages) {
            append(message.name, switch (message.body) {
              TextBody(:final text) => text,
              SettledBody(:final outcome) => outcome.status,
            });
          }
        case JobReportEntry(:final reports):
          for (final report in reports) {
            append(report.toolName, report.succeeded ? 'succeeded' : 'failed');
          }
        default:
          break;
      }
    }
    return SubagentReadView(blocks, origin: '$scope.0');
  }

  /// The final assistant message of [entries], block by block.
  factory SubagentReadView.answer(List<ConversationEntry> entries) {
    for (final entry in entries.reversed) {
      if (entry is! MessageEntry || entry.entry.role != Role.assistant) {
        continue;
      }
      return SubagentReadView([
        for (final block in entry.entry.blocks)
          if (block is TranscriptParagraphBlock && block.text.trim().isNotEmpty)
            SubagentReadBlock.fromTranscriptBlock(block, block.text),
      ]);
    }
    return const SubagentReadView([]);
  }

  /// Every persisted message of [entries], rendered block by block.
  factory SubagentReadView.transcript(List<ConversationEntry> entries) =>
      SubagentReadView([
        for (final entry in entries)
          if (entry is MessageEntry)
            for (final block in entry.entry.blocks)
              ?_rendered(entry.entry.role, block),
      ]);

  final List<SubagentReadBlock> blocks;

  final String? origin;

  SubagentRead recent({
    required int maxChars,
    required String activity,
    String? after,
  }) {
    if (activity.length > maxChars) {
      return SubagentReadBlockTooWide(activity.length);
    }
    final budget = maxChars - activity.length;
    var start = blocks.length;
    if (after == null) {
      var used = 0;
      while (start > 0) {
        final previous = blocks[start - 1].text.length + (used == 0 ? 0 : 2);
        if (used + previous > budget) break;
        used += previous;
        start--;
      }
      if (start == blocks.length && blocks.isNotEmpty) {
        return SubagentReadBlockTooWide(
          activity.length + blocks.last.text.length,
        );
      }
    } else if (after == origin) {
      start = 0;
    } else {
      final at = blocks.indexWhere((block) => block.cursor == after);
      if (at < 0) return const SubagentReadCursorLost();
      start = at + 1;
    }
    return _page(start, budget, activity: activity);
  }

  /// What reading this view whole costs, in tokens.
  int get tokens => blocks.fold(0, (total, block) => total + block.tokens);

  /// Takes whole blocks after the [after] cursor, up to [maxChars].
  SubagentRead page({required int maxChars, String? after, String? activity}) {
    var start = 0;
    if (after != null) {
      final at = blocks.indexWhere((block) => block.cursor == after);
      if (at < 0) return const SubagentReadCursorLost();
      start = at + 1;
    }
    final overhead = activity?.length ?? 0;
    if (activity != null && overhead > maxChars) {
      return SubagentReadBlockTooWide(overhead);
    }
    return _page(start, maxChars - overhead, activity: activity);
  }

  SubagentRead _page(int start, int maxChars, {String? activity}) {
    if (start >= blocks.length) {
      if (activity == null) return const SubagentReadEnd();
      return SubagentReadPage(
        text: '',
        activity: activity,
        next: origin == null ? null : blocks.lastOrNull?.cursor ?? origin,
        remaining: 0,
      );
    }

    final buffer = StringBuffer();
    var used = 0;
    var end = start;
    while (end < blocks.length) {
      final text = blocks[end].text;
      final cost = used == 0 ? text.length : text.length + 2;
      if (used + cost > maxChars) break;
      if (used > 0) buffer.write('\n\n');
      buffer.write(text);
      used += cost;
      end++;
    }

    if (end == start) {
      return SubagentReadBlockTooWide(
        (activity?.length ?? 0) + blocks[start].text.length,
      );
    }

    final remaining = blocks.length - end;
    return SubagentReadPage(
      text: buffer.toString(),
      activity: activity,
      next: remaining > 0 || origin != null ? blocks[end - 1].cursor : null,
      remaining: remaining,
    );
  }

  static SubagentReadBlock? _rendered(Role role, TranscriptBlock block) {
    SubagentReadBlock? render(String label, String text) => text.trim().isEmpty
        ? null
        : SubagentReadBlock.fromTranscriptBlock(block, '[$label] $text');
    return switch (block) {
      TranscriptParagraphBlock(:final text) => render(role.name, text),
      TranscriptReasoningBlock(:final text) => render(
        '${role.name} thinking',
        text,
      ),
      TranscriptSummaryBlock(:final text) => render('summary', text),
      TranscriptToolOutputBlock(:final text) => render('tool output', text),
      TranscriptToolCallBlock(:final toolCall) => render(
        'tool call',
        '${toolCall.name} ${toolCall.arguments}',
      ),
      TranscriptToolCallResponseBlock(:final response) => render(
        'tool result',
        response.modelText,
      ),
    };
  }
}
