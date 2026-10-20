import 'package:best_text/src/collab/authority.dart';
import 'package:best_text/src/core/change_set.dart';
import 'package:best_text/src/core/history.dart';
import 'package:best_text/src/core/span.dart';
import 'package:meta/meta.dart';

/// The text as a model read it, with the version its offsets refer to.
@immutable
final class Reading {
  /// [text] at [version].
  const Reading({required this.text, required this.version});

  /// The text.
  final String text;

  /// The version of [text].
  final int version;

  @override
  bool operator ==(Object other) =>
      other is Reading && other.text == text && other.version == version;

  @override
  int get hashCode => Object.hash(text, version);

  @override
  String toString() => 'Reading($version, ${text.length} chars)';
}

/// A model editing the text through tool calls that name offsets of the
/// version it last read; the authority rebases them over what the user
/// has typed since.
final class AiPeer {
  /// A peer called [actor] editing through the authority.
  AiPeer(this._authority, {this.actor = const Actor('ai')});

  final Authority _authority;

  /// Who the peer's edits are recorded as.
  final Actor actor;

  /// The text now, for the model to read before it edits.
  Reading read() => Reading(text: _authority.text, version: _authority.version);

  /// Replaces [range] of the text read at [readAt] with [text].
  ReceiveResult replace(Span range, String text, {required int readAt}) =>
      _send([Change(from: range.start, to: range.end, insert: text)], readAt);

  /// Inserts [text] at [offset] of the text read at [readAt].
  ReceiveResult insert(int offset, String text, {required int readAt}) =>
      _send([Change.insert(offset, text)], readAt);

  /// Starts writing at [offset] of the text read at [readAt]; each chunk
  /// written lands after the last.
  AiStream stream(int offset, {required int readAt}) =>
      AiStream._(this, offset, readAt);

  ReceiveResult _send(List<Change> changes, int baseVersion) =>
      _authority.receive(
        Update(changes: changes, actor: actor, baseVersion: baseVersion),
      );
}

/// A run of chunks landing one after another, each written against the
/// version the previous one produced.
final class AiStream {
  AiStream._(this._peer, this._offset, this._version);

  final AiPeer _peer;
  int _offset;
  int _version;

  /// The version the next chunk is written against.
  int get version => _version;

  /// Where the next chunk lands, in offsets of [version].
  int get offset => _offset;

  /// Appends [chunk] after everything written so far.
  ReceiveResult write(String chunk) {
    final result = _peer.insert(_offset, chunk, readAt: _version);
    if (result is UpdateApplied) {
      _version = result.version;
      _offset = _peer._authority.cursors.of(_peer.actor)!.head.offset;
    }
    return result;
  }
}
