import 'dart:async';

import 'package:best_text/src/core/editing_ops.dart';
import 'package:best_text/src/decorations/resolver.dart';
import 'package:best_text/src/decorations/tokenizer.dart';
import 'package:meta/meta.dart';

/// Something that happened to the suggestion popup.
@immutable
sealed class PopupEvent {
  const PopupEvent();
}

/// The token under edit now reads [query], or there is none.
final class QueryChanged extends PopupEvent {
  /// The new query, or null when no token is under edit.
  const QueryChanged(this.query);

  /// The sigil and body being typed.
  final String? query;
}

/// A resolver answered [query] with [items].
final class ResultsArrived extends PopupEvent {
  /// [items] for [query].
  const ResultsArrived(this.query, this.items);

  /// The query the items answer.
  final String query;

  /// The suggestions, best first.
  final List<Suggestion> items;
}

/// The highlight moves one item in [direction], wrapping.
final class MoveHighlight extends PopupEvent {
  /// Moves toward [direction].
  const MoveHighlight(this.direction);

  /// Backward is up the list.
  final Direction direction;
}

/// The popup closes without choosing.
final class Dismiss extends PopupEvent {
  /// Close.
  const Dismiss();
}

/// Where the suggestion popup stands.
@immutable
sealed class PopupState {
  const PopupState();

  /// The popup before anything happened.
  static const PopupState initial = Closed();

  /// The state after [event].
  PopupState on(PopupEvent event);
}

/// Nothing is shown.
final class Closed extends PopupState {
  /// Nothing shown.
  const Closed();

  @override
  PopupState on(PopupEvent event) => switch (event) {
    QueryChanged(:final query?) => Loading(query),
    QueryChanged() || ResultsArrived() || MoveHighlight() || Dismiss() => this,
  };

  @override
  bool operator ==(Object other) => other is Closed;

  @override
  int get hashCode => (Closed).hashCode;

  @override
  String toString() => 'Closed()';
}

/// Waiting on suggestions for [query].
final class Loading extends PopupState {
  /// Waiting for [query].
  const Loading(this.query);

  /// The query being answered.
  final String query;

  @override
  PopupState on(PopupEvent event) => switch (event) {
    QueryChanged(:final query?) => Loading(query),
    QueryChanged() || Dismiss() => const Closed(),
    ResultsArrived(:final query, :final items) when query == this.query =>
      items.isEmpty ? const Closed() : Open(query, items, 0),
    ResultsArrived() || MoveHighlight() => this,
  };

  @override
  bool operator ==(Object other) => other is Loading && other.query == query;

  @override
  int get hashCode => query.hashCode;

  @override
  String toString() => 'Loading($query)';
}

/// Showing [items] for [query], with [highlighted] chosen by the arrows.
final class Open extends PopupState {
  /// Shows [items] for [query].
  const Open(this.query, this.items, this.highlighted);

  /// The query the items answer.
  final String query;

  /// The suggestions shown, best first.
  final List<Suggestion> items;

  /// The index of the item the arrows chose.
  final int highlighted;

  /// The item the arrows chose.
  Suggestion get chosen => items[highlighted];

  @override
  PopupState on(PopupEvent event) => switch (event) {
    QueryChanged(:final query?) when query != this.query => Loading(query),
    QueryChanged(query: null) || Dismiss() => const Closed(),
    QueryChanged() => this,
    ResultsArrived(:final query, :final items) when query == this.query =>
      items.isEmpty ? const Closed() : Open(query, items, 0),
    ResultsArrived() => this,
    MoveHighlight(:final direction) => Open(
      query,
      items,
      (highlighted + (direction == Direction.backward ? -1 : 1)) % items.length,
    ),
  };

  @override
  bool operator ==(Object other) =>
      other is Open &&
      other.query == query &&
      other.highlighted == highlighted &&
      other.items.length == items.length &&
      Iterable.generate(
        items.length,
        (index) => other.items[index] == items[index],
      ).every((same) => same);

  @override
  int get hashCode => Object.hash(query, highlighted, Object.hashAll(items));

  @override
  String toString() => 'Open($query, ${items.length} items, $highlighted)';
}

/// Asks a token's resolver for suggestions after the typing pauses, and
/// hands each answer back tagged with the query it answers.
final class Suggester {
  /// Suggests from [resolvers], waiting [debounce] after the last query.
  Suggester(
    Iterable<Resolver> resolvers, {
    required this.onResults,
    this.debounce = const Duration(milliseconds: 150),
  }) : _resolvers = {
         for (final resolver in resolvers) resolver.sigil: resolver,
       };

  /// Told each answer and the query it is for.
  final void Function(String query, List<Suggestion> items) onResults;

  /// How long the typing must pause before a resolver is asked.
  final Duration debounce;

  final Map<Sigil, Resolver> _resolvers;
  Timer? _pending;
  var _disposed = false;

  /// The query text of [token]: its sigil and body.
  static String queryOf(Token token) => '${token.sigil.character}${token.body}';

  /// Asks for [token] once the typing pauses, dropping any earlier ask.
  void suggestFor(Token token) {
    cancel();
    _pending = Timer(debounce, () {
      final query = queryOf(token);
      unawaited(
        _resolvers[token.sigil]!.suggest(token.body).then((items) {
          if (!_disposed) onResults(query, items);
        }),
      );
    });
  }

  /// Drops the pending ask, if any.
  void cancel() {
    _pending?.cancel();
    _pending = null;
  }

  /// Stops every ask and answer.
  void dispose() {
    cancel();
    _disposed = true;
  }
}
