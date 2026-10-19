import 'dart:async';

import 'package:agent_repository/src/agent/agent_repository.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';

part 'follow_up_queue.mapper.dart';

/// What one session has waiting for the model: settled job reports in the
/// order they arrived, then at most one user draft.
@model
@MappableClass(
  generateMethods: GenerateMethods.equals | GenerateMethods.stringify,
)
final class FollowUpQueueState with FollowUpQueueStateMappable {
  const FollowUpQueueState({required this.reports, this.draft});

  static const empty = FollowUpQueueState(reports: []);

  final List<DeliveredJobReport> reports;
  final String? draft;

  bool get isEmpty => reports.isEmpty && draft == null;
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

  /// Ignored when the report's call was discarded.
  void addReport(DeliveredJobReport report) {
    if (_discarded.contains(report.callId)) return;
    _set(
      FollowUpQueueState(
        reports: [..._state.reports, report],
        draft: _state.draft,
      ),
    );
  }

  /// Drops the reports of [callIds], waiting now or arriving later.
  void discard(Iterable<String> callIds) {
    _discarded.addAll(callIds);
    _set(
      FollowUpQueueState(
        reports: [
          for (final report in _state.reports)
            if (!_discarded.contains(report.callId)) report,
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
        reports: _state.reports,
        draft: draft == null ? text : '$draft\n$text',
      ),
    );
  }

  /// Hands the draft back for editing, leaving the reports waiting.
  String? takeDraft() {
    final draft = _state.draft;
    if (draft != null) _set(FollowUpQueueState(reports: _state.reports));
    return draft;
  }

  /// Everything waiting, in delivery order, leaving the queue empty.
  FollowUpQueueState drain() {
    final batch = _state;
    _set(FollowUpQueueState.empty);
    return batch;
  }

  /// Empties the queue and forgets which calls were discarded.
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
