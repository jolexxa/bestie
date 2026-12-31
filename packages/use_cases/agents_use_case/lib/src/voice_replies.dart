part of 'agents_use_case.dart';

@model
final class _SpokenReply {
  const _SpokenReply(this.id, this.text);
  final int id;
  final String text;
}

/// Only the final answer after the last tool call is spoken. Interrupting
/// discards audio through a turn boundary, including events still in transit.
@model
final class _VoiceReplies {
  _VoiceReplies(this._discardThrough);

  int _discardThrough;
  final _draft = StringBuffer();
  final _waiting = Queue<String>();
  int _nextId = 0;
  _SpokenReply? _current;

  void add(SessionTurnEvent item) {
    if (item.sequence <= _discardThrough) return;
    switch (item.event) {
      case TurnText(:final text):
        _draft.write(text);
      case TurnCall():
        _draft.clear();
      case TurnEnded():
        final answer = _draft.toString();
        _draft.clear();
        if (item.event is TurnFinished) {
          final spoken = spokenText(answer);
          if (spoken.isNotEmpty) _waiting.add(spoken);
        }
      default:
        break;
    }
  }

  _SpokenReply? startNext() {
    if (_current != null || _waiting.isEmpty) return null;
    final reply = _SpokenReply(++_nextId, _waiting.removeFirst());
    _current = reply;
    return reply;
  }

  bool isCurrent(int id) => _current?.id == id;

  bool finish(int id) {
    if (!isCurrent(id)) return false;
    _current = null;
    return true;
  }

  _SpokenReply? interruptThrough(int sequence) {
    final reply = _current;
    _discardThrough = sequence;
    clear();
    return reply;
  }

  void clear() {
    _draft.clear();
    _waiting.clear();
    _current = null;
  }
}
