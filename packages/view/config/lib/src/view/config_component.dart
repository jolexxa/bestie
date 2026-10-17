import 'dart:async';

import 'package:app_use_case/app_use_case.dart';
import 'package:bestie_config_use_case/bestie_config_use_case.dart';
import 'package:bestie_config_view/src/state/config_cubit.dart';
import 'package:blocterm/blocterm.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';
import 'package:tool_protocol/tool_protocol.dart' show ToolDefinitions;

/// Hosts the [ConfigCubit] for the lifetime of the app and opens or closes
/// its session as the config overlay comes and goes in [overlayChanges].
@view
class ConfigComponent extends StatefulComponent {
  /// Creates a [ConfigComponent].
  const ConfigComponent({
    required this.overlayChanges,
    required this.onCloseRequested,
    required this.child,
    super.key,
  });

  /// The overlay covering the app, now and as it changes.
  final Stream<AppOverlay> overlayChanges;

  /// Requests that the router close the config overlay.
  final VoidCallback onCloseRequested;

  /// The subtree rendered below the config provider. The conditional
  /// `ConfigPageView` lives somewhere inside this subtree and reads the
  /// cubit from the ancestral provider.
  final Component child;

  @override
  State<ConfigComponent> createState() => _ConfigComponentState();
}

class _ConfigComponentState extends State<ConfigComponent> {
  StreamSubscription<AppOverlay>? _sub;

  /// The provided cubit, captured at creation.
  ConfigCubit? _cubit;

  /// Whether the config overlay was up at the last report.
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
    final open = overlay == AppOverlay.config;
    if (open == _open) return;
    _open = open;
    final cubit = _cubit;
    if (cubit == null) return;
    if (!open) {
      cubit.closeSession();
      return;
    }
    final tools = RepositoryProvider.of<ToolDefinitions>(context);
    cubit.openSession(toolCount: tools.definitions.length);
  }

  @override
  Component build(BuildContext context) {
    return BlocProvider<ConfigCubit>.create(
      create: (innerContext) => _cubit = ConfigCubit(
        configUseCase: RepositoryProvider.of<ConfigUseCase>(innerContext),
        layout: RepositoryProvider.of<ConfigLayout>(innerContext),
        toolCount: RepositoryProvider.of<ToolDefinitions>(
          innerContext,
        ).definitions.length,
      )..onCloseRequested = component.onCloseRequested,
      child: component.child,
    );
  }
}
