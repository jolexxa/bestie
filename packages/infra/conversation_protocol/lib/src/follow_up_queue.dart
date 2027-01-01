import 'package:conversation_protocol/src/agent_message.dart';
import 'package:conversation_protocol/src/agent_name.dart';
import 'package:conversation_protocol/src/agent_session_id.dart';
import 'package:conversation_protocol/src/conversation_entry.dart';
import 'package:conversation_protocol/src/job_report.dart';
import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';

part 'follow_up_queue.mapper.dart';

/// Something waiting to go in to the model besides the user's draft.
@model
@MappableClass(
  generateMethods: GenerateMethods.equals | GenerateMethods.stringify,
)
sealed class FollowUp with FollowUpMappable {
  const FollowUp();

  /// The call or agent it came from, which a discard names.
  String get source;
}

/// A background job settled.
@model
@MappableClass(
  generateMethods: GenerateMethods.equals | GenerateMethods.stringify,
)
final class JobReportFollowUp extends FollowUp with JobReportFollowUpMappable {
  const JobReportFollowUp(this.report);

  final DeliveredJobReport report;

  @override
  String get source => report.callId;
}

/// Another agent said something.
@model
@MappableClass(
  generateMethods: GenerateMethods.equals | GenerateMethods.stringify,
)
final class AgentMessageFollowUp extends FollowUp
    with AgentMessageFollowUpMappable {
  const AgentMessageFollowUp(this.message);

  final AgentMessage message;

  @override
  String get source => message.from;
}

/// A one-shot notification, journaled with automated messages so that it
/// cannot be mistaken for a user instruction.
@model
final class WatchFollowUp extends AgentMessageFollowUp {
  WatchFollowUp({
    required List<String> ids,
    required this.agent,
    required List<String> events,
    required this.target,
    required this.outcome,
    required this.summary,
    this.originId,
    Set<String> registrations = const {},
    this.transient = false,
  }) : origins = Set.unmodifiable({...registrations, ?originId}),
       ids = List.unmodifiable(ids),
       events = List.unmodifiable(events),
       super(
         AgentMessage(
           from: 'watch-${ids.first}',
           name: sender,
           body: TextBody(
             '$summary\n'
             'Watch ${ids.join(", ")} (${events.join(", ")}, target $target). '
             'Context only. No authorization is implied.',
           ),
         ),
       );

  static const sender = AgentName('SYSTEM');

  final List<String> ids;
  final AgentSessionId agent;
  final List<String> events;
  final String target;
  final String outcome;
  final String summary;
  final String? originId;
  final Set<String> origins;
  final bool transient;
}

/// Adjacent submissions from one input source form a single message.
@model
@MappableClass(
  generateMethods: GenerateMethods.equals | GenerateMethods.stringify,
)
final class UserDraft with UserDraftMappable {
  const UserDraft(this.text, {this.origin = MessageOrigin.written});

  final String text;
  final MessageOrigin origin;
}

/// Automated follow-ups arrive first. User input stays in submission order.
@model
@MappableClass(
  generateMethods: GenerateMethods.equals | GenerateMethods.stringify,
)
final class FollowUpQueueState with FollowUpQueueStateMappable {
  FollowUpQueueState({
    required List<FollowUp> waiting,
    List<UserDraft> drafts = const [],
  }) : waiting = List.unmodifiable(waiting),
       drafts = List.unmodifiable(drafts);

  const FollowUpQueueState._empty() : waiting = const [], drafts = const [];

  static const empty = FollowUpQueueState._empty();

  final List<FollowUp> waiting;
  final List<UserDraft> drafts;

  /// Text ready to display or return to the composer for editing.
  String? get draft =>
      drafts.isEmpty ? null : drafts.map((item) => item.text).join('\n');

  List<AgentMessage> get notices => [
    for (final notice in waiting.whereType<WatchFollowUp>())
      if (!notice.transient) notice.message,
  ];

  Set<String> get noticeOrigins => {
    for (final notice in waiting.whereType<WatchFollowUp>())
      if (!notice.transient) ...notice.origins,
  };

  Iterable<AgentSessionId> get senders => waiting
      .whereType<AgentMessageFollowUp>()
      .map((input) => input.message.from);

  bool get isEmpty => waiting.isEmpty && drafts.isEmpty;
}
