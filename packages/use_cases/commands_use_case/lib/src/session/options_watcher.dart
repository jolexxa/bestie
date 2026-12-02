import 'dart:async';

import 'package:command_protocol/command_protocol.dart';
import 'package:commands_use_case/src/commands_use_case.dart';
import 'package:intentions/intentions.dart';

/// Owns the subscription to the current choice param's option stream.
@PartOf(CommandsUseCase)
final class OptionsWatcher {
  OptionsWatcher({required this.onOptions});

  final void Function(List<Option<Object?>> options) onOptions;

  Param? _param;
  StreamSubscription<List<Option<Object?>>>? _sub;

  /// Follows [param]'s initial listing; `null` stops following anything.
  void watch(Param? param) {
    _param = param;
    _listen(switch (param) {
      ChoiceParam(:final options) => options,
      MultiChoiceParam(:final options) => options,
      _ => null,
    });
  }

  /// Re-lists for [query] when the current param searches for itself.
  void query(String query) {
    if (_param case ChoiceParam(filter: SearchFilter(:final search))) {
      _listen(search(query));
    }
  }

  /// Re-lists for [scope] when the current param offers it as a chip.
  void select(Object? scope) {
    if (_param case ChoiceParam(:final chips, :final listing)) {
      final offered = chips.any((chip) => chip.value == scope);
      if (offered && listing != null) {
        _listen(listing(scope), clearOptions: true);
      }
    }
  }

  void _listen(
    Stream<List<Option<Object?>>>? stream, {
    bool clearOptions = false,
  }) {
    unawaited(_sub?.cancel());
    _sub = null;
    if (clearOptions) onOptions(const []);
    _sub = stream?.listen(onOptions);
  }
}
