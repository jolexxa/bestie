import 'package:agent_repository/src/agent/agent_repository.dart';
import 'package:clock/clock.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:uuid/uuid.dart';

/// An ordered update from a live source. A null value withdraws its text.
@model
final class ModelContextUpdate {
  const ModelContextUpdate(this.source, this.version, this.text);

  final String source;
  final int version;
  final String? text;
}

/// Passive updates for one conversation. Each source has one pending value.
/// Updates are offered in the order their latest values arrived.
@model
@PartOf(AgentRepository)
final class ModelNotificationQueue {
  final _sources = <String, ModelContextUpdate>{};
  final _admitted = <String, ModelNotificationEntry>{};
  final _pending = <String, ModelNotificationEntry>{};
  final _offered = <String, MapEntry<String, ModelNotificationEntry>>{};

  void update(ModelContextUpdate update) {
    final key = update.source;
    _sources[key] = update;
    _pending.remove(key);
  }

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
    for (final update in _sources.values) {
      final key = update.source;
      final text = update.text?.trim() ?? '';
      if (text.isEmpty || text == _admitted[key]?.text) {
        _pending.remove(key);
      } else {
        post(key: key, text: text);
      }
    }
  }

  void _accept(String key, ModelNotificationEntry entry) {
    if (!identical(_pending[key], entry)) return;
    if (_sources.containsKey(key)) _admitted[key] = entry;
    _pending.remove(key);
  }

  void clear() {
    withdrawOffer();
    _admitted.clear();
    _pending.clear();
  }

  List<TranscriptEntry> pending(Iterable<TranscriptEntryId> activeIds) {
    _refresh(activeIds);
    _offered.clear();
    for (final entry in _pending.entries) {
      _offered[entry.value.id] = entry;
    }
    return [for (final entry in _offered.values) entry.value.transcriptEntry];
  }

  /// A newer observation can be waiting under the same source key.
  List<ModelNotificationEntry> accept(List<TranscriptEntry> entries) {
    final result = <ModelNotificationEntry>[];
    for (final entry in entries) {
      final accepted = _offered.remove(entry.id.value.uuid);
      if (accepted == null) continue;
      _accept(accepted.key, accepted.value);
      result.add(accepted.value);
    }
    return result;
  }

  void withdrawOffer() => _offered.clear();
}
