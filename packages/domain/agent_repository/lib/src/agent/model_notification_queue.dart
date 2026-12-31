import 'package:agent_repository/src/agent/agent_repository.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:clock/clock.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:uuid/uuid.dart';

/// Passive updates for one conversation. Each source has one pending value.
/// Updates are offered in the order their latest values arrived.
@model
@PartOf(AgentRepository)
final class ModelNotificationQueue {
  ModelNotificationQueue(this._sources);

  /// Live status is sampled at submission time, even between tool steps.
  final Map<String, String Function()> _sources;
  final _admitted = <String, ModelNotificationEntry>{};
  final _pending = <String, ModelNotificationEntry>{};

  void post({required String key, required String text}) {
    final content = text.trim();
    if (content.isEmpty || _pending[key]?.text == content) return;
    _pending.remove(key);
    _pending[key] = ModelNotificationEntry(
      id: const Uuid().v7(),
      timestamp: clock.now(),
      text: content,
    );
  }

  void _refresh(Iterable<TranscriptEntryId> activeIds) {
    // Compaction can preserve the unanswered exchange, including its notices.
    _admitted.removeWhere(
      (_, entry) => !activeIds.any((id) => id.value.uuid == entry.id),
    );
    for (final MapEntry(:key, value: read) in _sources.entries) {
      final text = read().trim();
      if (text.isEmpty || text == _admitted[key]?.text) {
        _pending.remove(key);
      } else {
        post(key: key, text: text);
      }
    }
  }

  void _accept(String key, ModelNotificationEntry entry) {
    if (_sources.containsKey(key)) _admitted[key] = entry;
    if (identical(_pending[key], entry)) _pending.remove(key);
  }

  void clear() {
    _admitted.clear();
    _pending.clear();
  }

  SubmissionContext openTurn({
    required bool Function() isCurrent,
    required void Function(ModelNotificationEntry) onAccepted,
  }) => _TurnNotifications(this, isCurrent, onAccepted);
}

/// Keeps the exact versions offered to this turn until admission. A newer
/// update can be waiting under the same key by the time the model replies.
final class _TurnNotifications implements SubmissionContext {
  _TurnNotifications(this._queue, this._isCurrent, this._onAccepted);

  final ModelNotificationQueue _queue;
  final bool Function() _isCurrent;
  final void Function(ModelNotificationEntry) _onAccepted;
  final _offered = <String, MapEntry<String, ModelNotificationEntry>>{};

  @override
  List<TranscriptEntry> pending(Iterable<TranscriptEntryId> activeIds) {
    if (!_isCurrent()) return const [];
    _queue._refresh(activeIds);
    _offered.clear();
    for (final entry in _queue._pending.entries) {
      _offered[entry.value.id] = entry;
    }
    return [for (final entry in _offered.values) entry.value.transcriptEntry];
  }

  @override
  void accept(List<TranscriptEntry> entries) {
    if (!_isCurrent()) return;
    for (final entry in entries) {
      final accepted = _offered.remove(entry.id.value.uuid);
      if (accepted == null) continue;
      _queue._accept(accepted.key, accepted.value);
      _onAccepted(accepted.value);
    }
  }
}
