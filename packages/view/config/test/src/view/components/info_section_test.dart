import 'dart:async';

import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:bestie_config_view/bestie_config_view.dart';
import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:blocterm/blocterm.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocterm/nocterm.dart';
import 'package:platform_repository/platform_repository.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:provider_repository/provider_repository.dart';
import 'package:provider_use_case/provider_use_case.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

import '../view_harness.dart';

class _MockOSPlatform extends Mock implements OSPlatform {}

class _MockOSPlatformRepository extends Mock implements OSPlatformRepository {}

class _MockProviderUseCase extends Mock implements ProviderUseCase {}

class _MockAgentRuntime extends Mock implements AgentRuntime {}

const model = ProviderModelRef(providerId: 'local', modelId: 'qwen3-8b');

const _read = ToolDefinition(
  name: 'read',
  description: 'Reads a file.',
  parameters: {
    'properties': {
      'path': {'type': 'string', 'description': 'Where the file is.'},
      'limit': {'type': 'integer'},
      'raw': 'not a schema',
    },
    'required': ['path'],
  },
  onProgress: '',
  onSuccess: '',
  onError: '',
);

const _clock = ToolDefinition(
  name: 'clock',
  description: 'Tells the time.',
  parameters: {},
  onProgress: '',
  onSuccess: '',
  onError: '',
);

ProviderStatusReady _ready() => ProviderStatusReady(
  model: const ResolvedModel(
    ref: model,
    name: 'Qwen 3 8B',
    providerName: 'Local models',
    contextWindow: 40960,
    supportsTools: true,
  ),
  runtime: _MockAgentRuntime(),
  maxAgents: 1,
  deviceBytes: null,
);

void main() {
  late _MockOSPlatform platform;
  late _MockOSPlatformRepository platformRepository;
  late _MockProviderUseCase provider;
  late StreamController<CreditsResult> credits;
  late ScrollController controller;
  late List<int> selected;

  setUp(() {
    platform = _MockOSPlatform();
    when(() => platform.os).thenReturn(OSKind.macos);
    when(() => platform.architecture).thenReturn(OSArchitecture.macosArm64);
    when(() => platform.configFile).thenReturn('~/.bestie/bestie.json');
    platformRepository = _MockOSPlatformRepository();
    when(
      () => platformRepository.copyToClipboard(any()),
    ).thenAnswer((_) async {});
    provider = _MockProviderUseCase();
    credits = StreamController<CreditsResult>.broadcast();
    when(() => provider.status).thenReturn(_ready());
    when(() => provider.lastCredits).thenReturn(null);
    when(() => provider.creditsStream).thenAnswer((_) => credits.stream);
    controller = ScrollController();
    selected = [];
  });

  tearDown(() async {
    controller.dispose();
    await credits.close();
  });

  Component info({
    List<ToolDefinition> tools = const [_read, _clock],
    int selectedIndex = 0,
  }) => MultiRepositoryProvider(
    providers: [
      RepositoryProvider<OSPlatform>.value(value: platform),
      RepositoryProvider<OSPlatformRepository>.value(value: platformRepository),
      RepositoryProvider<ToolDefinitions Function()>.value(
        value: () => ToolDefinitions(tools),
      ),
      const RepositoryProvider<AppInfo>.value(
        value: AppInfo(version: '1.2.3', description: 'A terminal bestie.'),
      ),
      RepositoryProvider<ProviderUseCase>.value(value: provider),
    ],
    child: themed(
      InfoSection(
        selectedIndex: selectedIndex,
        controller: controller,
        onSelect: selected.add,
      ),
    ),
  );

  test('lists the app, the provider, the paths and every tool', () async {
    await testNocterm('info section', size: const Size(70, 46), (
      tester,
    ) async {
      await tester.pumpComponent(info());
      await expectGolden(tester, 'info_section');
    });
  });

  test('leaves the tools out when there are none', () async {
    await testNocterm('info section no tools', size: const Size(70, 30), (
      tester,
    ) async {
      await tester.pumpComponent(info(tools: const []));
      expect(screenText(tester), isNot(contains('TOOLS')));
      expect(screenText(tester), contains('~/.bestie/bestie.json'));
    });
  });

  test('selects the row a click lands on', () async {
    await testNocterm('info section click', size: const Size(70, 30), (
      tester,
    ) async {
      await tester.pumpComponent(info(tools: const []));
      final row = screenText(tester)
          .split('\n')
          .indexWhere(
            (line) => line.contains('Platform'),
          );
      await tester.hover(10, row);
      await tester.tap(10, row);
      expect(selected, [2]);
    });
  });

  test('copies a finished selection to the clipboard', () async {
    await testNocterm('info section copy', size: const Size(70, 30), (
      tester,
    ) async {
      await tester.pumpComponent(info(tools: const []));
      await tester.press(2, 0);
      await tester.sendMouseEvent(
        const MouseEvent(
          button: MouseButton.left,
          x: 8,
          y: 0,
          pressed: true,
          isMotion: true,
        ),
      );
      await tester.release(8, 0);

      verify(() => platformRepository.copyToClipboard(any())).called(1);
    });
  });

  group('credits', () {
    Future<String> creditsAfter(CreditsResult? result) async {
      var text = '';
      await testNocterm('info section credits', size: const Size(90, 30), (
        tester,
      ) async {
        await tester.pumpComponent(info(tools: const []));
        if (result != null) {
          credits.add(result);
          await Future<void>.delayed(Duration.zero);
          await tester.pump();
        }
        text = screenText(tester);
      });
      return text;
    }

    test('asks for a refresh before any balance is in', () async {
      expect(
        await creditsAfter(null),
        contains('Not fetched yet — run "Refresh credits" from the palette.'),
      );
    });

    test('reads a balance as it comes back', () async {
      expect(
        await creditsAfter(
          const CreditsFetched(
            ProviderCredits(
              spent: 1.5,
              window: SpendWindow.lifetime,
              remaining: 8.5,
            ),
          ),
        ),
        contains(r'$1.50 used of $10.00 ($8.50 left)'),
      );
    });

    test('reads spend alone, with its window', () async {
      expect(
        await creditsAfter(
          const CreditsFetched(
            ProviderCredits(spent: 2, window: SpendWindow.lifetime),
          ),
        ),
        contains(r'$2.00 spent'),
      );
      expect(
        await creditsAfter(
          const CreditsFetched(
            ProviderCredits(spent: 2, window: SpendWindow.monthToDate),
          ),
        ),
        contains(r'$2.00 spent this month'),
      );
    });

    test('says when the balance failed or is not offered', () async {
      expect(
        await creditsAfter(const CreditsFailed(ProviderUnreachable('offline'))),
        contains('Failed: offline'),
      );
      expect(
        await creditsAfter(const CreditsUnsupported()),
        contains('Not offered by this provider.'),
      );
    });

    test('stops following the balance once it leaves the screen', () async {
      await testNocterm('info section gone', (tester) async {
        await tester.pumpComponent(info(tools: const []));
        expect(credits.hasListener, isTrue);

        await tester.pumpComponent(const SizedBox());
        expect(credits.hasListener, isFalse);
      });
    });
  });

  test('reads where the provider stands', () {
    expect(
      providerSummary(const ProviderStatusUnconfigured()),
      'Not configured',
    );
    expect(
      providerSummary(const ProviderStatusConnecting(model: model)),
      'Connecting to local:qwen3-8b…',
    );
    expect(
      providerSummary(
        const ProviderStatusConnecting(
          model: model,
          loading: LoadingModel(
            name: 'Qwen 3 8B',
            providerName: 'Local models',
            contextWindow: 40960,
            progress: ProviderModelLoading(0.62),
          ),
        ),
      ),
      'Loading Local models · Qwen 3 8B 62%',
    );
    expect(
      providerSummary(
        const ProviderStatusConnecting(
          model: model,
          loading: LoadingModel(
            name: 'Qwen 3 8B',
            providerName: 'Local models',
            contextWindow: 40960,
            progress: ProviderModelMeasuring(),
          ),
        ),
      ),
      'Measuring Local models · Qwen 3 8B…',
    );
    expect(providerSummary(_ready()), 'Local models · Qwen 3 8B (qwen3-8b)');
    expect(
      providerSummary(
        const ProviderStatusFailed(
          failure: ProviderAuthFailed('bad key'),
          model: model,
        ),
      ),
      'Failed: bad key',
    );
  });
}
