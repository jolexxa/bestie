import 'package:best_text/src/decorations/resolver.dart';
import 'package:best_text/src/decorations/tokenizer.dart';

/// A resolver that knows a fixed set of bodies, for tests and samples.
final class MapResolver implements Resolver {
  /// Answers for [sigil] from [entries], body to label.
  const MapResolver(this.sigil, this.entries);

  @override
  final Sigil sigil;

  /// Every body this resolver knows, with the label the popup shows.
  final Map<String, String> entries;

  @override
  Future<Verdict> resolve(String body) async =>
      entries.containsKey(body) ? const Resolved() : const Unknown();

  @override
  Future<List<Suggestion>> suggest(String query) async {
    final lower = query.toLowerCase();
    return [
      for (final MapEntry(key: body, value: label) in entries.entries)
        if (body.toLowerCase().startsWith(lower))
          Suggestion(body: body, label: label),
    ];
  }
}
