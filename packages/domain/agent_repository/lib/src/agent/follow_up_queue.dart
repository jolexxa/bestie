import 'dart:async';

import 'package:agent_repository/src/agent/agent_repository.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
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
             'Watch ${ids.join(", ")} (${events.join(", ")}, target $target). '
             '$summary Context only. No authorization is implied.',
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

/// What one session has waiting for the model: follow-ups in the order they
/// arrived, then at most one user draft.
@model
@MappableClass(
  generateMethods: GenerateMethods.equals | GenerateMethods.stringify,
)
final class FollowUpQueueState with FollowUpQueueStateMappable {
  const FollowUpQueueState({required this.waiting, this.draft});

  static const empty = FollowUpQueueState(waiting: []);

  final List<FollowUp> waiting;
  final String? draft;

  Iterable<AgentSessionId> get senders => waiting
      .whereType<AgentMessageFollowUp>()
      .map((input) => input.message.from);

  bool get isEmpty => waiting.isEmpty && draft == null;
}

/// Follow-ups waiting for a session's next breakpoint, or for it to come to
/// rest. A value holder: the session alone decides when it drains.
@model
@PartOf(AgentRepository)
class FollowUpQueue {
  final _controller = StreamController<FollowUpQueueState>.broadcast();
  final _discarded = <String>{};
  FollowUpQueueState _state = FollowUpQueueState.empty;

  Stream<FollowUpQueueState> get stream => _controller.stream;

  FollowUpQueueState get state => _state;

  bool get isEmpty => _state.isEmpty;

  /// Ignored when its source was discarded.
  void add(FollowUp followUp) {
    if (_discarded.contains(followUp.source)) return;
    _set(
      FollowUpQueueState(
        waiting: [..._state.waiting, followUp],
        draft: _state.draft,
      ),
    );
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
        draft: _state.draft,
      ),
    );
  }

  /// Joins [text] onto the draft already waiting, on its own line.
  void appendDraft(String text) {
    final draft = _state.draft;
    _set(
      FollowUpQueueState(
        waiting: _state.waiting,
        draft: draft == null ? text : '$draft\n$text',
      ),
    );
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
