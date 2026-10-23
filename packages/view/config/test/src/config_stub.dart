import 'dart:async';

import 'package:bestie_config_use_case/bestie_config_use_case.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class MockConfigUseCase extends Mock implements ConfigUseCase {}

final _fallbackKey = ConfigKey<int>(
  id: 'fallback',
  path: const ['fallback'],
  codec: ConfigCodecs.integers,
  defaultValue: () => 0,
  field: const OpaqueField<int>(label: 'Fallback', description: 'unused'),
);

/// Lets `any()` stand in for an address or an edit.
void registerConfigFallbacks() {
  registerFallbackValue(_fallbackKey.global);
  registerFallbackValue(const ConfigEditBase.clear());
}

/// An edit that sets [value].
Matcher setsTo(Object? value) => isA<SetConfigValue<Object?>>().having(
  (edit) => edit.value,
  'value',
  value,
);

/// A [MockConfigUseCase] that reads each address from [values], else from
/// its key's default, and keeps what [ConfigUseCase.updateBase] sets or
/// clears so later reads see it. Typed text is taken as is.
final class StubbedConfig {
  StubbedConfig([Map<ConfigAddressBase, Object?> values = const {}])
    : values = {...values} {
    when(() => useCase.changes).thenAnswer((_) => changes.stream);
    when(
      () => useCase.resolveBase(any()),
    ).thenAnswer((invocation) => _valueAt(_addressOf(invocation)));
    when(() => useCase.inspectBase(any())).thenAnswer((invocation) {
      final address = _addressOf(invocation);
      return Resolved<Object?>(
        value: _valueAt(address),
        source: this.values.containsKey(address) ? address : null,
      );
    });
    when(
      () => useCase.isExplicitBase(any()),
    ).thenAnswer(
      (invocation) => this.values.containsKey(_addressOf(invocation)),
    );
    when(() => useCase.updateBase(any(), any())).thenAnswer((invocation) {
      final address = _addressOf(invocation);
      switch (invocation.positionalArguments[1] as ConfigEditBase) {
        case SetConfigValue(:final value):
          this.values[address] = value;
        case ClearConfigValue():
          this.values.remove(address);
      }
    });
    when(
      () => useCase.applyText(any(), any()),
    ).thenReturn(const ConfigTextApplied());
  }

  final useCase = MockConfigUseCase();
  final Map<ConfigAddressBase, Object?> values;

  /// Announces config changes to whoever listens to the use case.
  final changes = StreamController<ConfigChange>.broadcast();

  Future<void> dispose() => changes.close();

  Object? _valueAt(ConfigAddressBase address) => values.containsKey(address)
      ? values[address]
      : address.key.defaultObjectValue();

  static ConfigAddressBase _addressOf(Invocation invocation) =>
      invocation.positionalArguments.first as ConfigAddressBase;
}
