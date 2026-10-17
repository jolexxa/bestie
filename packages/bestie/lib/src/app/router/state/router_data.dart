import 'package:app_use_case/app_use_case.dart';
import 'package:bestie_ui/bestie_ui.dart' show AppMode;
import 'package:intentions/intentions.dart';

@model
class RouterData {
  AppMode mode = AppMode.chat;
  AppOverlay overlay = AppOverlay.none;
}
