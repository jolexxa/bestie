import 'dart:async';

import 'package:bestie_commands_use_case/src/commands_use_case.dart';
import 'package:bestie_commands_use_case/src/session/command_session_data.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:intentions/intentions.dart';

/// A watcher that manages subscriptions to the visible pane's content
/// and status streams.
@PartOf(CommandsUseCase)
final class PaneWatcher {
  PaneWatcher({
    required this.onContent,
    required this.onStatus,
    required this.onFailed,
  });

  final void Function(PaneContent content) onContent;
  final void Function(PaneStatus? status) onStatus;
  final void Function(Object error) onFailed;

  StreamSubscription<PaneContent>? _content;
  StreamSubscription<PaneStatus?>? _status;

  /// Follows [frame]'s pane for its last listed query; `null` stops
  /// following anything.
  void watch(PaneFrame? frame) {
    unawaited(_content?.cancel());
    unawaited(_status?.cancel());
    _content = null;
    _status = null;
    if (frame == null) return;
    _content = _listenContent(frame);
    _status = frame.pane.status.listen(onStatus, onError: onFailed);
  }

  /// Re-lists [frame] for its query when its pane searches for itself.
  void query(PaneFrame frame) {
    if (frame.pane.filter != PaneFilter.search) return;
    unawaited(_content?.cancel());
    _content = _listenContent(frame);
  }

  StreamSubscription<PaneContent> _listenContent(PaneFrame frame) => frame.pane
      .content(switch (frame.pane.filter) {
        PaneFilter.search => frame.listedQuery,
        PaneFilter.fuzzy || PaneFilter.none => '',
      })
      .listen(onContent, onError: onFailed);
}
