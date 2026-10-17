// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'provider_settings.dart';

class ProviderSettingsMapper extends ClassMapperBase<ProviderSettings> {
  ProviderSettingsMapper._();

  static ProviderSettingsMapper? _instance;
  static ProviderSettingsMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ProviderSettingsMapper._());
      ProviderModelRefMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'ProviderSettings';

  static ProviderModelRef? _$model(ProviderSettings v) => v.model;
  static const Field<ProviderSettings, ProviderModelRef> _f$model = Field(
    'model',
    _$model,
  );
  static int _$maxAgents(ProviderSettings v) => v.maxAgents;
  static const Field<ProviderSettings, int> _f$maxAgents = Field(
    'maxAgents',
    _$maxAgents,
  );

  @override
  final MappableFields<ProviderSettings> fields = const {
    #model: _f$model,
    #maxAgents: _f$maxAgents,
  };

  static ProviderSettings _instantiate(DecodingData data) {
    return ProviderSettings(
      model: data.dec(_f$model),
      maxAgents: data.dec(_f$maxAgents),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin ProviderSettingsMappable {
  @override
  String toString() {
    return ProviderSettingsMapper.ensureInitialized().stringifyValue(
      this as ProviderSettings,
    );
  }

  @override
  bool operator ==(Object other) {
    return ProviderSettingsMapper.ensureInitialized().equalsValue(
      this as ProviderSettings,
      other,
    );
  }

  @override
  int get hashCode {
    return ProviderSettingsMapper.ensureInitialized().hashValue(
      this as ProviderSettings,
    );
  }
}

