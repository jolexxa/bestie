import 'dart:async';

import 'package:bestie_commands_use_case/src/commands_use_case.dart';
import 'package:command_protocol/command_protocol.dart';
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

  void _listen(Stream<List<Option<Object?>>>? stream) {
    unawaited(_sub?.cancel());
    _sub = stream?.listen(onOptions);
  }
}
