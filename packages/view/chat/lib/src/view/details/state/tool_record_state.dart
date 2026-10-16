import 'package:bestie_chat_view/src/view/details/state/tool_record_data.dart';
import 'package:bestie_chat_view/src/view/details/state/tool_record_input.dart';
import 'package:bestie_chat_view/src/view/details/state/tool_record_output.dart';
import 'package:bestie_tools_use_case/bestie_tools_use_case.dart';
import 'package:intentions/intentions.dart';
import 'package:logic_blocks/logic_blocks.dart';

/// Base state for what a tool call shows of the text record it left.
@model
sealed class ToolRecordState extends StateLogic<ToolRecordState> {
  ToolRecordState() {
    on<RecordPublished>(_onPublished);
  }

  ToolRecordData get data => get<ToolRecordData>();

  Transition _onPublished(RecordPublished input) {
    final wasText = data.text;
    final wasReading = data.reading;
    switch (input.attachment) {
      case ToolRecordReady(:final text):
        data
          ..text = text
          ..reading = null;
      case ToolRecordReading(:final bytes):
        data
          ..text = null
          ..reading = bytes;
      case ToolRecordNone():
        data
          ..text = null
          ..reading = null;
    }

    if (wasText == data.text && wasReading == data.reading) return toSelf();

    return _route();
  }

  /// Lands on whether there is text to draw, a record on its way, or
  /// nothing — telling the view each time the answer changes.
  Transition _route() {
    output(const RecordChanged());
    if (data.text != null) {
      return this is ToolRecordAttached ? toSelf() : to<ToolRecordAttached>();
    }
    if (data.reading != null) {
      return this is ToolRecordPending ? toSelf() : to<ToolRecordPending>();
    }
    return to<ToolRecordEmpty>();
  }
}

/// The call has nothing to show — it left no record, or the record is gone.
@model
final class ToolRecordEmpty extends ToolRecordState {}

/// The call left a record and it is being read; the chrome is drawn while
/// the contents are on their way.
@model
final class ToolRecordPending extends ToolRecordState {
  /// How much of the record is on its way, as it sits on disk.
  int get bytes => data.reading!;
}

/// The record is in memory, ready to draw.
@model
final class ToolRecordAttached extends ToolRecordState {
  String get text => data.text!;
}
