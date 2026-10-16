import 'package:bestie_chat_view/src/view/details/state/shell_call_data.dart';
import 'package:bestie_chat_view/src/view/details/state/shell_call_input.dart';
import 'package:bestie_chat_view/src/view/details/state/shell_call_output.dart';
import 'package:bestie_shell_use_case/bestie_shell_use_case.dart';
import 'package:intentions/intentions.dart';
import 'package:logic_blocks/logic_blocks.dart';
import 'package:shell_repository/shell_repository.dart';

/// Base state for what a tool call shows of its shell.
@model
sealed class ShellCallState extends StateLogic<ShellCallState> {
  ShellCallState() {
    on<AttachmentPublished>(_onPublished);
  }

  ShellCallData get data => get<ShellCallData>();

  Transition _onPublished(AttachmentPublished input) {
    final drawn = data.surface;
    final wasLoading = this is ShellCallPending;
    switch (input.attachment) {
      case ShellCallLive(:final session):
        if (identical(session, data.session)) return toSelf();
        data
          ..session = session
          ..recorded = null;
      case ShellCallReplay(:final surface):
        data
          ..session = null
          ..recorded = surface;
      case ShellCallReading() || ShellCallNone():
        data
          ..session = null
          ..recorded = null;
    }

    final loading = input.attachment is ShellCallReading;

    if (identical(drawn, data.surface) && loading == wasLoading) {
      return toSelf();
    }

    return _route(loading: loading);
  }

  /// Lands on whether there is a terminal to draw, a record on its way, or
  /// nothing — telling the view each time the answer changes.
  Transition _route({required bool loading}) {
    output(const AttachmentChanged());
    if (data.surface != null) {
      return this is ShellCallAttached ? toSelf() : to<ShellCallAttached>();
    }
    if (loading) {
      return this is ShellCallPending ? toSelf() : to<ShellCallPending>();
    }
    return this is ShellCallEmpty ? toSelf() : to<ShellCallEmpty>();
  }
}

/// The call has nothing to show — it is not a shell call, or it ran one and
/// kept no record of it.
@model
final class ShellCallEmpty extends ShellCallState {}

/// The call left a record and it is being read and parsed off the main
/// isolate; the chrome is drawn while the contents are on their way.
@model
final class ShellCallPending extends ShellCallState {}

/// There is a terminal to draw, live or replayed.
@model
final class ShellCallAttached extends ShellCallState {
  TerminalSurface get surface => data.surface!;

  /// Whether what is drawn is the shell itself rather than a record of it.
  bool get isLive => data.session != null;

  /// The record being drawn, with what is known about the whole of it, or
  /// null while the shell itself is.
  RecordedShell? get replay => isLive ? null : data.recorded;
}
