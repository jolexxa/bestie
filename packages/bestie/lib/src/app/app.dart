import 'dart:async';

import 'package:app_terminal_environment_use_case/app_terminal_environment_use_case.dart';
import 'package:bestie/src/app/app_context.dart';
import 'package:bestie/src/app/app_theme_provider.dart';
import 'package:bestie/src/app/input_trace.dart';
import 'package:bestie/src/app/router/router_component.dart';
import 'package:bestie/src/common/theme_effects/theme_effects_scope.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:blocterm/blocterm.dart';
import 'package:config_protocol/config_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// Builds the provider tree and runs the TUI.
Future<void> runBestieApp(
  TuiContext deps, {
  TerminalBackend? backend,
  InputCounts? inputCounts,
}) {
  return runApp(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider.value(value: deps.app.platform),
        RepositoryProvider.value(value: deps.app.platformRepository),
        RepositoryProvider.value(value: deps.appTerminalEnvironmentUseCase),
        RepositoryProvider.value(value: deps.appUseCase),
        RepositoryProvider.value(value: deps.mascotUseCase),
        RepositoryProvider.value(value: deps.app.terminalHost),
        RepositoryProvider.value(value: deps.session.shellUseCase),
        RepositoryProvider.value(value: deps.app.configUseCase),
        RepositoryProvider.value(value: deps.app.configKeys.app),
        RepositoryProvider.value(value: deps.app.configLayout),
        RepositoryProvider.value(value: deps.appInfo),
        RepositoryProvider.value(value: deps.credits),
        RepositoryProvider.value(value: deps.session.toolDefinitions),
        RepositoryProvider.value(value: deps.providerUseCase),
        RepositoryProvider<Map<String, ConfigCollectionEditor>>.value(
          value: Map.unmodifiable({
            deps.mcpConfigUseCase.collectionId: deps.mcpConfigUseCase,
            deps.providerUseCase.collectionId: deps.providerUseCase,
          }),
        ),
        RepositoryProvider.value(value: deps.session.agentRepository),
        RepositoryProvider.value(value: deps.session.agentsUseCase),
        RepositoryProvider.value(value: deps.session.sandboxUseCase),
        RepositoryProvider.value(value: deps.session.toolsUseCase),
        RepositoryProvider.value(value: deps.commandsUseCase),
      ],
      child: inputCounts == null
          ? const BestieApp()
          : Builder(
              builder: (_) => InputTrace(
                counts: inputCounts,
                binding: TerminalBinding.instance,
                overlay: deps.appUseCase.overlayStream,
                focus: deps.appUseCase.keyFocusStream,
                child: const BestieApp(),
              ),
            ),
    ),
    backend: backend,
  );
}

@view
class BestieApp extends StatefulComponent {
  const BestieApp({super.key});

  @override
  State<BestieApp> createState() => _BestieAppState();
}

class _BestieAppState extends State<BestieApp> {
  StreamSubscription<int>? _exitSub;

  @override
  void initState() {
    super.initState();
    final environment = RepositoryProvider.of<AppTerminalEnvironmentUseCase>(
      context,
    )..reassertInputCapture();
    // The use case owns the quit intent; the view performs the framework
    // teardown — the same path Ctrl+C already unwinds through.
    _exitSub = environment.exitRequested.listen(
      (code) => TerminalBinding.instance.requestShutdown(code),
    );
  }

  @override
  void dispose() {
    unawaited(_exitSub?.cancel());
    super.dispose();
  }

  @override
  Component build(BuildContext context) {
    return const AppThemeProvider(
      child: SizeClassProvider(
        child: Directionality(
          direction: TextDirection.ltr,
          child: ThemeEffectsScope(child: Router()),
        ),
      ),
    );
  }
}
