import 'package:intentions/intentions.dart';
import 'package:tool_protocol/tool_protocol.dart';

@model
class ConfigData {
  ConfigData({required this.selectedPageId, required this.tools});

  /// Id of the currently selected `ConfigPage`.
  String selectedPageId;
  String? openedCollection;
  int selectedIndex = 0;
  String? editError;
  String? saveError;
  List<ToolDefinition> tools;
}
