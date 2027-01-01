import 'package:bestie_config_view/src/state/config_output.dart';
import 'package:intentions/intentions.dart';
import 'package:tool_protocol/tool_protocol.dart';

@model
sealed class ConfigInput {
  const ConfigInput();
}

@model
final class ToolsChanged extends ConfigInput {
  const ToolsChanged(this.tools);
  final List<ToolDefinition> tools;
}

@model
final class MoveSelection extends ConfigInput {
  const MoveSelection(this.delta);
  final int delta;
}

@model
final class ChangePage extends ConfigInput {
  const ChangePage(this.delta);
  final int delta;
}

@model
final class InlineAdjust extends ConfigInput {
  const InlineAdjust(this.delta);
  final int delta;
}

@model
final class BeginEdit extends ConfigInput {
  const BeginEdit();
}

@model
final class ResetParam extends ConfigInput {
  const ResetParam();
}

@model
final class ConfirmEdit extends ConfigInput {
  const ConfirmEdit(this.text);
  final String text;
}

@model
final class CancelEdit extends ConfigInput {
  const CancelEdit();
}

@model
final class RequestClose extends ConfigInput {
  const RequestClose();
}

@model
final class ConfigChanged extends ConfigInput {
  const ConfigChanged();
}

@model
final class OpenSession extends ConfigInput {
  const OpenSession();
}

@model
final class CloseSession extends ConfigInput {
  const CloseSession();
}

@model
final class SelectRow extends ConfigInput {
  const SelectRow(this.index);
  final int index;
}

@model
final class CollectionEventOccurred extends ConfigInput {
  const CollectionEventOccurred(this.event);
  final ConfigOutput event;
}

@model
final class CollectionPageRequested extends ConfigInput {
  const CollectionPageRequested(this.delta);
  final int delta;
}
