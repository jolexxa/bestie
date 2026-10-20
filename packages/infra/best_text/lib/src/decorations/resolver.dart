import 'dart:async';

import 'package:best_text/src/decorations/tokenizer.dart';
import 'package:meta/meta.dart';

/// Whether a token's body names something real.
@immutable
sealed class Resolution {
  const Resolution();
}

/// A resolver's verdict on a body.
sealed class Verdict extends Resolution {
  const Verdict();
}

/// The body names something real.
final class Resolved extends Verdict {
  /// The body is real; its chip opens with [glyph], if any.
  const Resolved({this.glyph = ''});

  /// What the chip shows before the body: a kind marker, or nothing.
  final String glyph;

  @override
  bool operator ==(Object other) => other is Resolved && other.glyph == glyph;

  @override
  int get hashCode => glyph.hashCode;

  @override
  String toString() => 'Resolved($glyph)';
}

/// The body names nothing.
final class Unknown extends Verdict {
  /// The body is not real.
  const Unknown();

  @override
  bool operator ==(Object other) => other is Unknown;

  @override
  int get hashCode => (Unknown).hashCode;

  @override
  String toString() => 'Unknown()';
}

/// The resolver has not answered yet.
final class Pending extends Resolution {
  /// No answer yet.
  const Pending();

  @override
  bool operator ==(Object other) => other is Pending;

  @override
  int get hashCode => (Pending).hashCode;

  @override
  String toString() => 'Pending()';
}

/// One completion the popup can offer for a token body.
@immutable
final class Suggestion {
  /// Offers [body], shown as [label].
  const Suggestion({required this.body, String? label}) : label = label ?? body;

  /// What the token's body becomes when accepted.
  final String body;

  /// What the popup shows for it.
  final String label;

  @override
  bool operator ==(Object other) =>
      other is Suggestion && other.body == body && other.label == label;

  @override
  int get hashCode => Object.hash(body, label);

  @override
  String toString() => 'Suggestion($body)';
}

/// Answers for one sigil's tokens: whether a body is real, and what bodies
/// a partial one could become.
abstract interface class Resolver {
  /// The sigil whose tokens this resolver answers for.
  Sigil get sigil;

  /// Whether [body] names something real.
  Future<Verdict> resolve(String body);

  /// The bodies that [query] could be completed to.
  Future<List<Suggestion>> suggest(String query);
}

/// Remembers every answer by sigil and body, asking each resolver once.
final class ResolutionCache {
  /// Caches answers from [resolvers], one per sigil.
  ResolutionCache(Iterable<Resolver> resolvers)
    : _resolvers = {for (final resolver in resolvers) resolver.sigil: resolver};

  final Map<Sigil, Resolver> _resolvers;
  final Map<String, Resolution> _answers = {};
  final List<void Function()> _listeners = [];
  var _disposed = false;

  /// The sigils that have a resolver.
  Iterable<Sigil> get sigils => _resolvers.keys;

  /// The answer for [token], asking its resolver on the first lookup.
  Resolution lookup(Token token) {
    final key = '${token.sigil.character}${token.body}';
    final known = _answers[key];
    if (known != null) return known;
    _answers[key] = const Pending();
    unawaited(
      _resolvers[token.sigil]!.resolve(token.body).then((answer) {
        if (_disposed) return;
        _answers[key] = answer;
        for (final listener in List.of(_listeners)) {
          listener();
        }
      }),
    );
    return const Pending();
  }

  /// Calls [listener] whenever an answer arrives.
  void addListener(void Function() listener) => _listeners.add(listener);

  /// Stops calling [listener].
  void removeListener(void Function() listener) => _listeners.remove(listener);

  /// Drops late answers and every listener.
  void dispose() {
    _disposed = true;
    _listeners.clear();
  }
}
