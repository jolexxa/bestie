import 'dart:io';

import 'package:bestie_config/bestie_config.dart';
import 'package:bestie_config_use_case/bestie_config_use_case.dart';
import 'package:config_repository/config_repository.dart';
import 'package:test/test.dart';

final _primaryCap = ConfigKey<int>(
  id: 'runtime.primary_context_cap',
  path: const ['runtime', 'primaryContextCap'],
  codec: ConfigCodecs.integers,
  defaultValue: () => 0,
  field: const NumericField(
    label: 'Cap',
    description: 'Tokens.',
    min: 0,
    max: 100000,
    step: 1,
  ),
  effect: ConfigEffect.onCommit,
);

void main() {
  late Directory tmp;
  late ConfigDataSource store;
  late ConfigUseCase useCase;
  late List<ConfigAddressBase?> editing;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('cow_config_editing_test_');
    store = ConfigDataSource(configFile: '${tmp.path}/bestie.json')..load();
    useCase = ConfigUseCase(ConfigRepository(dataSource: store));
    editing = [];
    final sub = useCase.editingStream.listen(editing.add);
    addTearDown(sub.cancel);
  });

  tearDown(() async {
    await useCase.dispose();
    tmp.deleteSync(recursive: true);
  });

  Future<void> pump() => Future<void>.delayed(Duration.zero);

  test('starts with nothing being edited', () async {
    await pump();
    expect(useCase.editingAddress, isNull);
    expect(editing, [null]);
  });

  test('beginEditing publishes the address inside a session', () async {
    useCase
      ..beginSession()
      ..beginEditing(_primaryCap.global);
    await pump();

    expect(useCase.editingAddress, _primaryCap.global);
    expect(editing, [null, _primaryCap.global]);
  });

  test('beginEditing outside a session does nothing', () async {
    useCase.beginEditing(_primaryCap.global);
    await pump();

    expect(useCase.editingAddress, isNull);
    expect(editing, [null]);
  });

  test('beginEditing the same address again publishes nothing', () async {
    useCase
      ..beginSession()
      ..beginEditing(_primaryCap.global)
      ..beginEditing(_primaryCap.global);
    await pump();

    expect(editing, [null, _primaryCap.global]);
  });

  test('endEditing clears the address', () async {
    useCase
      ..beginSession()
      ..beginEditing(_primaryCap.global)
      ..endEditing();
    await pump();

    expect(useCase.editingAddress, isNull);
    expect(editing, [null, _primaryCap.global, null]);
  });

  test('applyText rejects text that does not parse and keeps editing', () {
    useCase
      ..beginSession()
      ..beginEditing(_primaryCap.global);

    final result = useCase.applyText(_primaryCap.global, 'lots');

    expect(result, const ConfigTextRejected('Invalid value'));
    expect(useCase.editingAddress, _primaryCap.global);
    expect(useCase.resolve(_primaryCap.global), 0);
  });

  test('applyText rejects a value the field refuses and keeps editing', () {
    useCase
      ..beginSession()
      ..beginEditing(_primaryCap.global);

    final result = useCase.applyText(_primaryCap.global, '200000');

    expect(result, isA<ConfigTextRejected>());
    expect((result as ConfigTextRejected).message, contains('between'));
    expect(useCase.editingAddress, _primaryCap.global);
  });

  test('applyText stages a good value and ends editing', () async {
    useCase
      ..beginSession()
      ..beginEditing(_primaryCap.global);

    final result = useCase.applyText(_primaryCap.global, '8192');
    await pump();

    expect(result, const ConfigTextApplied());
    expect(useCase.editingAddress, isNull);
    expect(useCase.resolve(_primaryCap.global), 8192);
    expect(store.user.read(['runtime', 'primaryContextCap']), isNull);
  });

  test('applyText outside a session commits straight away', () {
    final result = useCase.applyText(_primaryCap.global, '4096');

    expect(result, const ConfigTextApplied());
    expect(store.user.read(['runtime', 'primaryContextCap']), 4096);
  });

  test('a rejection compares by its message', () {
    final word = ['value'].first;
    final left = ConfigTextRejected('Invalid $word');
    const right = ConfigTextRejected('Invalid value');
    expect(left, right);
    expect(left.hashCode, right.hashCode);
    expect(left, isNot(const ConfigTextRejected('Must be between')));
  });

  test('endSession clears the address', () async {
    useCase
      ..beginSession()
      ..beginEditing(_primaryCap.global)
      ..endSession();
    await pump();

    expect(useCase.editingAddress, isNull);
    expect(editing.last, isNull);
  });

  test('cancelSession clears the address', () async {
    useCase
      ..beginSession()
      ..beginEditing(_primaryCap.global)
      ..cancelSession();
    await pump();

    expect(useCase.editingAddress, isNull);
    expect(editing.last, isNull);
  });
}
