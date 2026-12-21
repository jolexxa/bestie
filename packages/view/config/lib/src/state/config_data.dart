import 'package:intentions/intentions.dart';

@model
class ConfigData {
  ConfigData({required this.selectedPageId});

  /// Id of the currently selected `ConfigPage`.
  String selectedPageId;
  String? openedCollection;
  int selectedIndex = 0;
  String? editError;
  String? saveError;
  int toolCount = 0;
}
