import 'dart:async';

import 'package:app_use_case/app_use_case.dart';
import 'package:bestie/src/app/router/state/router_cubit.dart';
import 'package:bestie/src/app/router/state/router_data.dart';
import 'package:bestie/src/app/router/state/router_input.dart';
import 'package:bestie/src/app/router/state/router_output.dart';
import 'package:bestie_ui/bestie_ui.dart' show AppMode;
import 'package:intentions/intentions.dart';
import 'package:logic_blocks/logic_blocks.dart';

@PartOf(RouterCubit)
final class RouterLogic extends LogicBlock<RouterState> {
  RouterLogic({required AppUseCase app}) : _app = app {
    set(RouterData());
    set(RoutingState());
  }

  final AppUseCase _app;
  StreamSubscription<AppOverlay>? _overlaySub;

  @override
  void onStart() {
    _overlaySub = _app.overlayStream.listen(
      (overlay) => input(OverlayChanged(overlay)),
    );
  }

  @override
  void onStop() {
    unawaited(_overlaySub?.cancel());
    _overlaySub = null;
  }

  @override
  Transition getInitialState() => to<RoutingState>();
}

// ── States ────────────────────────────────────────────────

@model
sealed class RouterState extends StateLogic<RouterState> {
  RouterData get data => get<RouterData>();

  /// The current app mode.
  AppMode get mode => data.mode;

  /// The overlay covering the modes, if any.
  AppOverlay get overlay => data.overlay;

  /// Whether the config overlay is open.
  bool get configOpen => overlay == AppOverlay.config;

  /// Whether the command palette overlay is open.
  bool get paletteOpen => overlay == AppOverlay.palette;

  /// Whether any modal overlay is covering the modes.
  bool get overlayOpen => overlay != AppOverlay.none;
}

@model
final class RoutingState extends RouterState {
  RoutingState() {
    on<NextMode>((_) {
      data.mode = data.mode.next;
      output(const RouterStateUpdated());
      return toSelf();
    });
    on<PreviousMode>((_) {
      data.mode = data.mode.previous;
      output(const RouterStateUpdated());
      return toSelf();
    });
    on<SwitchToMode>((input) {
      if (input.mode == data.mode) return toSelf();
      data.mode = input.mode;
      output(const RouterStateUpdated());
      return toSelf();
    });
    on<OverlayChanged>((input) {
      if (input.overlay == data.overlay) return toSelf();
      data.overlay = input.overlay;
      output(const RouterStateUpdated());
      return toSelf();
    });
  }
}
