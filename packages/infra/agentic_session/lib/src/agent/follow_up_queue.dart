import 'dart:async';

import 'package:conversation_protocol/conversation_protocol.dart';

export 'package:conversation_protocol/conversation_protocol.dart'
    show
        AgentMessageFollowUp,
        FollowUp,
        FollowUpQueueState,
        JobReportFollowUp,
        UserDraft,
        WatchFollowUp;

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
