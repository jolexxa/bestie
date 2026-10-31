// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'config_text_result.dart';

class ConfigTextRejectedMapper extends ClassMapperBase<ConfigTextRejected> {
  ConfigTextRejectedMapper._();

  static ConfigTextRejectedMapper? _instance;
  static ConfigTextRejectedMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ConfigTextRejectedMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'ConfigTextRejected';

  static String _$message(ConfigTextRejected v) => v.message;
  static const Field<ConfigTextRejected, String> _f$message = Field(
    'message',
    _$message,
  );

  @override
  final MappableFields<ConfigTextRejected> fields = const {
    #message: _f$message,
  };

  static ConfigTextRejected _instantiate(DecodingData data) {
    return ConfigTextRejected(data.dec(_f$message));
  }

  @override
  final Function instantiate = _instantiate;

  static ConfigTextRejected fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<ConfigTextRejected>(map);
  }

  static ConfigTextRejected fromJson(String json) {
    return ensureInitialized().decodeJson<ConfigTextRejected>(json);
  }
}

mixin ConfigTextRejectedMappable {
  String toJson() {
    return ConfigTextRejectedMapper.ensureInitialized()
        .encodeJson<ConfigTextRejected>(this as ConfigTextRejected);
  }

  Map<String, dynamic> toMap() {
    return ConfigTextRejectedMapper.ensureInitialized()
        .encodeMap<ConfigTextRejected>(this as ConfigTextRejected);
  }

  ConfigTextRejectedCopyWith<
    ConfigTextRejected,
    ConfigTextRejected,
    ConfigTextRejected
  >
  get copyWith =>
      _ConfigTextRejectedCopyWithImpl<ConfigTextRejected, ConfigTextRejected>(
        this as ConfigTextRejected,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return ConfigTextRejectedMapper.ensureInitialized().stringifyValue(
      this as ConfigTextRejected,
    );
  }

  @override
  bool operator ==(Object other) {
    return ConfigTextRejectedMapper.ensureInitialized().equalsValue(
      this as ConfigTextRejected,
      other,
    );
  }

  @override
  int get hashCode {
    return ConfigTextRejectedMapper.ensureInitialized().hashValue(
      this as ConfigTextRejected,
    );
  }
}

extension ConfigTextRejectedValueCopy<$R, $Out>
    on ObjectCopyWith<$R, ConfigTextRejected, $Out> {
  ConfigTextRejectedCopyWith<$R, ConfigTextRejected, $Out>
  get $asConfigTextRejected => $base.as(
    (v, t, t2) => _ConfigTextRejectedCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class ConfigTextRejectedCopyWith<
  $R,
  $In extends ConfigTextRejected,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({String? message});
  ConfigTextRejectedCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _ConfigTextRejectedCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, ConfigTextRejected, $Out>
    implements ConfigTextRejectedCopyWith<$R, ConfigTextRejected, $Out> {
  _ConfigTextRejectedCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<ConfigTextRejected> $mapper =
      ConfigTextRejectedMapper.ensureInitialized();
  @override
  $R call({String? message}) =>
      $apply(FieldCopyWithData({if (message != null) #message: message}));
  @override
  ConfigTextRejected $make(CopyWithData data) =>
      ConfigTextRejected(data.get(#message, or: $value.message));

  @override
  ConfigTextRejectedCopyWith<$R2, ConfigTextRejected, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _ConfigTextRejectedCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

