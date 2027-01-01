import 'package:agent_runtime_protocol/agent_runtime_protocol.dart'
    show SubmissionRequirements, TranscriptEntry;
import 'package:clock/clock.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:uuid/uuid.dart';

/// An ordered update from a live source. A null value withdraws its text.
final class ModelContextUpdate {
  const ModelContextUpdate(this.source, this.version, this.text);

  final String source;
  final int version;
  final String? text;
}

/// Passive updates for one conversation. Each source has one pending value.
/// Updates are offered in the order their latest values arrived.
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

  /// A withdrawal also invalidates a fallback based on the same observation.
  bool isCurrent(List<TranscriptEntry> entries) =>
      entries.every((entry) => _offered.containsKey(entry.id.value.uuid)) &&
      _offered.values.every(
        (offer) => identical(_pending[offer.key], offer.value),
      );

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

/// A live observation can be withdrawn independently of event delivery.
abstract interface class LiveContext {
  String? get text;
}

/// Required only while the originating tool result is in the prompt.
abstract interface class CallContext implements LiveContext {
  String get callId;
}

/// Re-read the authoritative value at handoff. A changed binding invalidates
/// the frozen request even when all its optional content was omitted.
final class RequiredInputs implements SubmissionRequirements {
  RequiredInputs(this._sources)
    : _snapshot = {for (final source in _sources) source: source.text};

  factory RequiredInputs.inWindow(
    Set<LiveContext> sources,
    List<TranscriptEntry> window,
  ) {
    if (sources.any((source) => source is CallContext)) {
      final active = {
        for (final entry in window)
          for (final block in entry.toolResponseBlocks) block.response.callId,
      };
      sources.removeWhere(
        (source) => source is CallContext && !active.contains(source.callId),
      );
    }
    return RequiredInputs(sources);
  }

  final Set<LiveContext> _sources;
  final Map<LiveContext, String?> _snapshot;

  @override
  late final List<String> messages = List.unmodifiable([
    for (final text in _snapshot.values)
      if (text != null) '<bestie_notification>\n$text\n</bestie_notification>',
  ]);

  @override
  bool get current =>
      _sources.length == _snapshot.length &&
      _snapshot.entries.every(
        (entry) =>
            _sources.contains(entry.key) && entry.key.text == entry.value,
      );
}
