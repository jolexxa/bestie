import 'package:best_text/best_text.dart';
import 'package:bestie_config_view/src/view/components/config_row.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/legacy.dart';
import 'package:bestie_ui/testing.dart';
import 'package:config_repository/config_repository.dart';
import 'package:config_repository/testing.dart';
import 'package:local_models_use_case/local_models_use_case.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

double _defaultTemperature() => 0.7;

ConfigKey<double> _temperature({
  String? unsetLabel,
  ConfigResolution<double> resolution = const ConfigResolution.exact(),
}) => ConfigKey<double>(
  id: 'provider.sampling.temperature',
  path: const ['provider', 'sampling', 'temperature'],
  codec: ConfigCodecs.doubles,
  defaultValue: _defaultTemperature,
  resolution: resolution,
  field: NumericField<double>(
    label: 'Temperature',
    description: 'randomness',
    min: 0,
    max: 2,
    step: 0.1,
    unsetLabel: unsetLabel,
  ),
);

final _qwen = ConfigScope.path(const ['models', 'qwen']);

final ConfigKey<String> _apiKey = ConfigKey<String>(
  id: 'provider.api_key',
  path: const ['provider', 'api_key'],
  codec: ConfigCodecs.strings,
  defaultValue: () => '',
  field: const OpaqueField<String>(
    label: 'API key',
    description: 'how the provider knows you',
    secret: true,
  ),
);

ConfigKey<String> _prompt({String Function()? defaultValue}) =>
    ConfigKey<String>(
      id: 'chat.system_prompt',
      path: const ['chat', 'systemPrompt'],
      codec: ConfigCodecs.strings,
      defaultValue: defaultValue ?? () => '',
      field: const OpaqueField<String>(
        label: 'Prompt',
        description: 'what the agent is told',
        maxLines: 3,
      ),
    );

Component _row(ConfigAddressBase address, ConfigView resolver) => AppTheme(
  data: appThemeDefault,
  child: TuiTheme(
    data: appThemeDefault.tui,
    child: ConfigRow(
      address: address,
      resolver: resolver,
      isSelected: false,
      isEditing: false,
    ),
  ),
);

Future<void> _render(
  ConfigAddressBase address,
  ConfigView resolver,
  void Function(TerminalState screen) check,
) => testNocterm('config row', (tester) async {
  await tester.pumpComponent(_row(address, resolver));
  check(tester.terminalState);
}, size: const Size(60, 4));

Component _editing(
  ConfigAddressBase address,
  ConfigView resolver, {
  required EditorController controller,
  String? editError,
  ValueChanged<String>? onConfirm,
}) => AppTheme(
  data: appThemeDefault,
  child: TuiTheme(
    data: appThemeDefault.tui,
    child: ConfigRow(
      address: address,
      resolver: resolver,
      isSelected: true,
      isEditing: true,
      editController: controller,
      editError: editError,
      onConfirm: onConfirm,
    ),
  ),
);

void main() {
  test('shows the unset label while nobody has chosen a value', () async {
    await _render(
      _temperature(unsetLabel: 'model default').global,
      FakeConfigRepository(),
      (screen) {
        expect(screen, containsText('model default'));
        expect(screen, isNot(containsText('0.7')));
      },
    );
  });

  test(
    'token setup shows the full settings link and environment fallback',
    () async {
      final key = LocalModelsConfigKeys.defaults(
        hasEnvironmentToken: true,
      ).huggingFaceToken;
      await _render(key.global, FakeConfigRepository(), (screen) {
        expect(screen, containsText('HF_TOKEN'));
        expect(screen, containsText('~/.bestie/bestie.json'));
        expect(screen, containsText('https://huggingface.co/settings/tokens'));
      });
    },
  );

  test('shows the chosen value over the unset label', () async {
    await _render(
      _temperature(unsetLabel: 'model default').global,
      FakeConfigRepository({'provider.sampling.temperature': 0.3}),
      (screen) {
        expect(screen, containsText('0.3'));
        expect(screen, containsText('set'));
        expect(screen, isNot(containsText('model default')));
      },
    );
  });

  test('shows the default when the field has no unset label', () async {
    await _render(
      _temperature().global,
      FakeConfigRepository(),
      (screen) => expect(screen, containsText('0.7')),
    );
  });

  test('marks a value a scope inherits from its parent', () async {
    final key = _temperature(resolution: const ConfigResolution.scoped());

    await _render(
      key.at(_qwen),
      FakeConfigRepository({'provider.sampling.temperature': 0.3}),
      (screen) {
        expect(screen, containsText('0.3'));
        expect(screen, containsText('inherited'));
      },
    );
  });

  test('flags a stored value the field rejects', () async {
    await testNocterm('config row invalid', (tester) async {
      await tester.pumpComponent(
        _row(
          _temperature().global,
          FakeConfigRepository({'provider.sampling.temperature': 5.0}),
        ),
      );
      expect(
        tester.terminalState,
        containsText('⚠ Must be between 0.0 and 2.0'),
      );
      final value = screenText(tester).split('\n').first.indexOf('5.0');
      expect(
        tester.terminalState.getCellAt(value, 0)!.style.color,
        appThemeDefault.error,
      );
    }, size: const Size(60, 4));
  });

  test('a selected row names the arrows that adjust it', () async {
    await testNocterm('config row selected', (tester) async {
      await tester.pumpComponent(
        AppTheme(
          data: appThemeDefault,
          child: TuiTheme(
            data: appThemeDefault.tui,
            child: ConfigRow(
              address: _temperature().global,
              resolver: FakeConfigRepository(),
              isSelected: true,
              isEditing: false,
            ),
          ),
        ),
      );
      await expectGolden(tester, 'config_row_selected');
    }, size: const Size(60, 4));
  });

  group('editing one line', () {
    test(
      'types into an editor in place of the value and description',
      () async {
        await testNocterm('config row editing', (tester) async {
          final controller = EditorController(text: '0.4');
          addTearDown(controller.dispose);
          final confirmed = <String>[];
          await tester.pumpComponent(
            _editing(
              _temperature().global,
              FakeConfigRepository(),
              controller: controller,
              onConfirm: confirmed.add,
            ),
          );
          final text = screenText(tester);
          expect(text, contains('0.4'));
          expect(text, isNot(contains('randomness')));
          expect(text, isNot(contains('◂ ▸')));

          await tester.sendEnter();
          expect(confirmed, ['0.4']);
        }, size: const Size(60, 4));
      },
    );

    test('shows why the last try was refused', () async {
      await testNocterm('config row edit error', (tester) async {
        final controller = EditorController(text: 'warm');
        addTearDown(controller.dispose);
        await tester.pumpComponent(
          _editing(
            _temperature().global,
            FakeConfigRepository(),
            controller: controller,
            editError: 'Invalid value',
          ),
        );
        expect(tester.terminalState, containsText('⚠ Invalid value'));
      }, size: const Size(60, 4));
    });
  });

  group('a multi-line value', () {
    Future<void> browse(
      ConfigKey<String> key,
      FakeConfigRepository resolver,
      String summary,
    ) => _render(
      key.global,
      resolver,
      (screen) => expect(screen, containsText(summary)),
    );

    test('reads as its default while unset', () async {
      await browse(_prompt(), FakeConfigRepository(), '(default)');
      await browse(
        _prompt(defaultValue: () => 'be kind\nbe brief'),
        FakeConfigRepository(),
        '(default · 2 lines)',
      );
    });

    test('reads as its size once set', () async {
      await browse(
        _prompt(),
        FakeConfigRepository({'chat.system_prompt': ''}),
        '(empty)',
      );
      await browse(
        _prompt(),
        FakeConfigRepository({'chat.system_prompt': 'a\nbc'}),
        '4 chars · 2 lines',
      );
    });

    test('edits in an editor as tall as the field allows', () async {
      await testNocterm('config row multi-line edit', (tester) async {
        final controller = EditorController(text: 'one\ntwo\nthree');
        addTearDown(controller.dispose);
        await tester.pumpComponent(
          _editing(
            _prompt().global,
            FakeConfigRepository(),
            controller: controller,
          ),
        );
        await expectGolden(tester, 'config_row_multi_line_edit');
      }, size: const Size(40, 7));
    });
  });

  test('masks a secret while browsing', () async {
    await _render(
      _apiKey.global,
      FakeConfigRepository({'provider.api_key': 'sk-123'}),
      (screen) {
        expect(screen, containsText('••••••••'));
        expect(screen, isNot(containsText('sk-123')));
      },
    );
  });
}
