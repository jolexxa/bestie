// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'kv_cache_type.dart';

class KvCacheTypeMapper extends EnumMapper<KvCacheType> {
  KvCacheTypeMapper._();

  static KvCacheTypeMapper? _instance;
  static KvCacheTypeMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = KvCacheTypeMapper._());
    }
    return _instance!;
  }

  static KvCacheType fromValue(dynamic value) {
    ensureInitialized();
    return MapperContainer.globals.fromValue(value);
  }

  @override
  KvCacheType decode(dynamic value) {
    switch (value) {
      case r'f16':
        return KvCacheType.f16;
      case r'q8_0':
        return KvCacheType.q8_0;
      case r'q4_0':
        return KvCacheType.q4_0;
      default:
        throw MapperException.unknownEnumValue(value);
    }
  }

  @override
  dynamic encode(KvCacheType self) {
    switch (self) {
      case KvCacheType.f16:
        return r'f16';
      case KvCacheType.q8_0:
        return r'q8_0';
      case KvCacheType.q4_0:
        return r'q4_0';
    }
  }
}

extension KvCacheTypeMapperExtension on KvCacheType {
  String toValue() {
    KvCacheTypeMapper.ensureInitialized();
    return MapperContainer.globals.toValue<KvCacheType>(this) as String;
  }
}

