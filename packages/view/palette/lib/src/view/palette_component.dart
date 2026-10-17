import 'dart:async';

import 'package:app_use_case/app_use_case.dart';
import 'package:bestie_commands_use_case/bestie_commands_use_case.dart';
import 'package:bestie_palette_view/src/state/palette_cubit.dart';
import 'package:blocterm/blocterm.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// Hosts the [PaletteCubit] for the lifetime of the app and opens or closes
/// its session as the palette comes and goes in [overlayChanges].
@view
class PaletteComponent extends StatefulComponent {
  /// Creates a [PaletteComponent].
  const PaletteComponent({
    required this.overlayChanges,
    required this.onCloseRequested,
    required this.child,
    super.key,
  });

  /// The overlay covering the app, now and as it changes.
  final Stream<AppOverlay> overlayChanges;

  /// Requests that the router close the palette overlay.
  final VoidCallback onCloseRequested;

  /// The subtree rendered below the palette provider.
  final Component child;

  @override
  State<PaletteComponent> createState() => _PaletteComponentState();
}

class _PaletteComponentState extends State<PaletteComponent> {
  StreamSubscription<AppOverlay>? _sub;

  /// The provided cubit, captured at creation.
  PaletteCubit? _cubit;

  /// Whether the palette was up at the last report.
  bool _open = false;

  @override
  void initState() {
    super.initState();
    _sub = component.overlayChanges.listen(_onOverlayChanged);
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }

  void _onOverlayChanged(AppOverlay overlay) {
    final open = overlay == AppOverlay.palette;
    if (open == _open) return;
    _open = open;
    final cubit = _cubit;
    if (cubit == null) return;
    if (open) {
      cubit.openSession();
    } else {
      cubit.closeSession();
    }
  }

  @override
  Component build(BuildContext context) {
    return BlocProvider<PaletteCubit>.create(
      create: (innerContext) => _cubit = PaletteCubit(
        commands: RepositoryProvider.of<CommandsUseCase>(innerContext),
      )..onCloseRequested = component.onCloseRequested,
      child: component.child,
    );
  }
}
