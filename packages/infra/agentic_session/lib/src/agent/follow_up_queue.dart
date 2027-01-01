import 'dart:async';

import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:dart_mappable/dart_mappable.dart';

part 'follow_up_queue.mapper.dart';

/// Something waiting to go in to the model besides the user's draft.
@MappableClass(
  generateMethods: GenerateMethods.equals | GenerateMethods.stringify,
)
sealed class FollowUp with FollowUpMappable {
  const FollowUp();

  /// The call or agent it came from, which a discard names.
  String get source;
}

/// A background job settled.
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
final class WatchFollowUp extends AgentMessageFollowUp {
  WatchFollowUp({
    required this.ids,
    required this.agent,
    required this.events,
    required this.target,
    required this.outcome,
    required this.summary,
  }) : super(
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
}

/// Adjacent submissions from one input source form a single message.
@MappableClass(
  generateMethods: GenerateMethods.equals | GenerateMethods.stringify,
)
final class UserDraft with UserDraftMappable {
  const UserDraft(this.text, {this.origin = MessageOrigin.written});

  final String text;
  final MessageOrigin origin;
}

/// Automated follow-ups arrive first. User input stays in submission order.
@MappableClass(
  generateMethods: GenerateMethods.equals | GenerateMethods.stringify,
)
final class FollowUpQueueState with FollowUpQueueStateMappable {
  const FollowUpQueueState({required this.waiting, this.drafts = const []});

  static const empty = FollowUpQueueState(waiting: []);

  final List<FollowUp> waiting;
  final List<UserDraft> drafts;

  /// Text ready to display or return to the composer for editing.
  String? get draft =>
      drafts.isEmpty ? null : drafts.map((item) => item.text).join('\n');

  List<AgentMessage> get notices => [
    for (final notice in waiting.whereType<WatchFollowUp>()) notice.message,
  ];

  Iterable<AgentSessionId> get senders => waiting
      .whereType<AgentMessageFollowUp>()
      .map((input) => input.message.from);

  bool get isEmpty => waiting.isEmpty && drafts.isEmpty;
}

/// Follow-ups waiting for a session's next breakpoint, or for it to come to
/// rest. A value holder: the session alone decides when it drains.
class FollowUpQueue {
  final _controller = StreamController<FollowUpQueueState>.broadcast();
  final _discarded = <String>{};
  FollowUpQueueState _state = FollowUpQueueState.empty;

  Stream<FollowUpQueueState> get stream => _controller.stream;

  FollowUpQueueState get state => _state;

  bool get isEmpty => _state.isEmpty;

  /// A new worker or job can reuse an id from discarded history.
  void acceptSource(String id) => _discarded.remove(id);

  /// True if the delivery was queued.
  bool add(FollowUp followUp) {
    if (_discarded.contains(followUp.source)) return false;
    _set(
      FollowUpQueueState(
        waiting: [..._state.waiting, followUp],
        drafts: _state.drafts,
      ),
    );
    return true;
  }

  /// Drops what [sources] send, waiting now or arriving later.
  void discard(Iterable<String> sources) {
    _discarded.addAll(sources);
    _set(
      FollowUpQueueState(
        waiting: [
          for (final followUp in _state.waiting)
            if (!_discarded.contains(followUp.source)) followUp,
        ],
        drafts: _state.drafts,
      ),
    );
  }

  void restoreDrafts(List<UserDraft> drafts) {
    _set(
      FollowUpQueueState(
        waiting: _state.waiting,
        drafts: [...drafts, ..._state.drafts],
      ),
    );
  }

  void project(Iterable<FollowUp> waiting) {
    _set(
      FollowUpQueueState(
        waiting: List.unmodifiable([
          ...waiting,
          ..._state.waiting.whereType<WatchFollowUp>(),
        ]),
        drafts: _state.drafts,
      ),
    );
  }

  void appendDraft(
    String text, {
    MessageOrigin origin = MessageOrigin.written,
  }) {
    final drafts = [..._state.drafts];
    var combined = text;
    if (drafts.lastOrNull?.origin == origin) {
      final previous = drafts.removeLast();
      combined = '${previous.text}\n$text';
    }
    drafts.add(UserDraft(combined, origin: origin));
    _set(FollowUpQueueState(waiting: _state.waiting, drafts: drafts));
  }

  /// Hands the draft back for editing, leaving the follow-ups waiting.
  String? takeDraft() {
    final draft = _state.draft;
    if (draft != null) _set(FollowUpQueueState(waiting: _state.waiting));
    return draft;
  }

  /// Everything waiting, in delivery order, leaving the queue empty.
  FollowUpQueueState drain() {
    final batch = _state;
    _set(FollowUpQueueState.empty);
    return batch;
  }

  /// Empties the queue and forgets which sources were discarded.
  void clear() {
    _discarded.clear();
    _set(FollowUpQueueState.empty);
  }

  void _set(FollowUpQueueState state) {
    _state = state;
    _controller.add(state);
  }

  Future<void> dispose() => _controller.close();
}
