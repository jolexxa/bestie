import 'package:app_use_case/app_use_case.dart';
import 'package:bestie_ui/bestie_ui.dart' show AppMode;
import 'package:intentions/intentions.dart';

@model
sealed class RouterInput {
  const RouterInput();
}

@model
final class NextMode extends RouterInput {
  const NextMode();
}

/// Jump directly to [mode]. The mouse equivalent of cycling with
/// `NextMode`/`PreviousMode` — a click on a mode tab lands on it.
@model
final class SwitchToMode extends RouterInput {
  const SwitchToMode(this.mode);

  final AppMode mode;
}

@model
final class PreviousMode extends RouterInput {
  const PreviousMode();
}

/// The app reported which overlay covers it.
@model
final class OverlayChanged extends RouterInput {
  const OverlayChanged(this.overlay);

  final AppOverlay overlay;
}
