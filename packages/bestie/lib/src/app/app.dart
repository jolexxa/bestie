import 'dart:async';

import 'package:app_terminal_environment_use_case/app_terminal_environment_use_case.dart';
import 'package:bestie/src/app/app_context.dart';
import 'package:bestie/src/app/app_theme_provider.dart';
import 'package:bestie/src/app/router/router_component.dart';
import 'package:bestie/src/common/theme_effects/theme_effects_scope.dart';
import 'package:bestie_chat_view/bestie_chat_view.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:blocterm/blocterm.dart';
import 'package:config_protocol/config_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// Builds the provider tree and runs the TUI.
Future<void> runBestieApp(
  TuiContext deps, {
  TerminalBackend? backend,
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
        RepositoryProvider.value(value: deps.workspace),
        RepositoryProvider.value(value: deps.app.configUseCase),
        RepositoryProvider.value(value: deps.app.configKeys.app),
        RepositoryProvider.value(value: deps.app.configLayout),
        RepositoryProvider.value(value: deps.appInfo),
        RepositoryProvider.value(value: deps.credits),
      ],
      child: BestieApp(deps: deps),
    ),
    backend: backend,
  );
}

@view
class BestieApp extends StatefulComponent {
  const BestieApp({required this.deps, super.key});
  final TuiContext deps;

  @override
  State<BestieApp> createState() => _BestieAppState();
}

class _BestieAppState extends State<BestieApp> {
  StreamSubscription<int>? _exitSub;
  late final StreamSubscription<TuiSessionState> _sessions;
  late TuiSessionState _state;

  @override
  void initState() {
    super.initState();
    _state = component.deps.sessions.value;
    _sessions = component.deps.sessions.listen((value) {
      if (identical(value, _state)) return;
      setState(() => _state = value);
    });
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
    unawaited(_sessions.cancel());
    super.dispose();
  }

  @override
  Component build(BuildContext context) {
    return AppThemeProvider(
      child: SizeClassProvider(
        child: Directionality(
          direction: TextDirection.ltr,
          child: ThemeEffectsScope(
            child: ShellWorkspaceScope(child: _sessionContent()),
          ),
        ),
      ),
    );
  }

  Component _sessionContent() => switch (_state) {
    TuiOpening() => const Center(child: Text('Opening conversation…')),
    final TuiUnavailable failure => Focusable(
      focused: true,
      onKeyEvent: (event) {
        if (event.logicalKey != LogicalKey.enter) return false;
        unawaited(component.deps.retry(failure));
        return true;
      },
      child: Center(child: Text('${failure.reason} Press Enter to retry.')),
    ),
    final TuiSession graph => MultiRepositoryProvider(
      key: ValueKey(graph.openId),
      providers: [
        RepositoryProvider.value(value: graph.session.shellUseCase),
        RepositoryProvider.value(value: graph.providerUseCase),
        RepositoryProvider<Map<String, ConfigCollectionEditor>>.value(
          value: Map.unmodifiable({
            graph.mcpConfigUseCase.collectionId: graph.mcpConfigUseCase,
            graph.providerUseCase.collectionId: graph.providerUseCase,
          }),
        ),
        RepositoryProvider.value(value: graph.session.agentsUseCase),
        RepositoryProvider.value(value: graph.session.sandboxUseCase),
        RepositoryProvider.value(value: graph.session.toolsUseCase),
        RepositoryProvider.value(value: graph.commandsUseCase),
      ],
      child: const Router(),
    ),
  };
}
