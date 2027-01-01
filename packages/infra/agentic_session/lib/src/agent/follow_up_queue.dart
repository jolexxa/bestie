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

/// The agent reserves one immutable batch while a write is outstanding.
/// Later arrivals stay editable, and a refusal consumes nothing.
class FollowUpQueue {
  final _controller = StreamController<FollowUpQueueState>.broadcast();
  final _discarded = <String>{};
  FollowUpQueueState _state = FollowUpQueueState.empty;
  FollowUpQueueState? _reserved;
  final _arrivals = <String>{};

  /// Restored deliveries wait until live work or user input wakes this agent.
  bool get canWake =>
      _arrivals.isNotEmpty ||
      _state.drafts.isNotEmpty ||
      _state.waiting.any((item) => item is WatchFollowUp);

  int get _reservedDrafts => _reserved?.drafts.length ?? 0;
  bool get reserved => _reserved != null;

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

  void project(Map<String, FollowUp> deliveries, {Set<String>? waitingBefore}) {
    _arrivals.retainAll(deliveries.keys);
    if (waitingBefore != null) {
      _arrivals.addAll(
        deliveries.keys.where((id) => !waitingBefore.contains(id)),
      );
    }
    _set(
      FollowUpQueueState(
        waiting: [
          ...deliveries.values,
          ..._state.waiting.whereType<WatchFollowUp>(),
        ],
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
    if (drafts.length > _reservedDrafts && drafts.last.origin == origin) {
      final previous = drafts.removeLast();
      combined = '${previous.text}\n$text';
    }
    drafts.add(UserDraft(combined, origin: origin));
    _set(FollowUpQueueState(waiting: _state.waiting, drafts: drafts));
  }

  /// Hands the draft back for editing, leaving the follow-ups waiting.
  String? takeDraft() {
    if (_state.drafts.length <= _reservedDrafts) return null;
    final draft = _state.drafts
        .skip(_reservedDrafts)
        .map((d) => d.text)
        .join('\n');
    _set(
      FollowUpQueueState(
        waiting: _state.waiting,
        drafts: _state.drafts.take(_reservedDrafts).toList(),
      ),
    );
    return draft;
  }

  FollowUpQueueState reserve({bool draftsOnly = false}) {
    assert(_reserved == null, 'Only one admission may be in progress.');
    return _reserved = FollowUpQueueState(
      waiting: draftsOnly ? const [] : _state.waiting,
      drafts: _state.drafts,
    );
  }

  void settle(FollowUpQueueState batch, {required bool admitted}) {
    if (!identical(_reserved, batch)) return;
    _reserved = null;
    if (!admitted) return;
    final used = Set<FollowUp>.identity()..addAll(batch.waiting);
    _set(
      FollowUpQueueState(
        waiting: _state.waiting.where((item) => !used.contains(item)).toList(),
        drafts: _state.drafts.skip(batch.drafts.length).toList(),
      ),
    );
  }

  /// Empties the queue and forgets which sources were discarded.
  void clear() {
    _discarded.clear();
    _arrivals.clear();
    _reserved = null;
    _set(FollowUpQueueState.empty);
  }

  void _set(FollowUpQueueState state) {
    _state = state;
    _controller.add(state);
  }

  Future<void> dispose() => _controller.close();
}
