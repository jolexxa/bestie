// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'llama_pooling_type.dart';

class LlamaPoolingTypeMapper extends EnumMapper<LlamaPoolingType> {
  LlamaPoolingTypeMapper._();

  static LlamaPoolingTypeMapper? _instance;
  static LlamaPoolingTypeMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = LlamaPoolingTypeMapper._());
    }
    return _instance!;
  }

  static LlamaPoolingType fromValue(dynamic value) {
    ensureInitialized();
    return MapperContainer.globals.fromValue(value);
  }

  @override
  LlamaPoolingType decode(dynamic value) {
    switch (value) {
      case r'none':
        return LlamaPoolingType.none;
      case r'mean':
        return LlamaPoolingType.mean;
      case r'cls':
        return LlamaPoolingType.cls;
      case r'last':
        return LlamaPoolingType.last;
      case r'rank':
        return LlamaPoolingType.rank;
      default:
        throw MapperException.unknownEnumValue(value);
    }
  }

  @override
  dynamic encode(LlamaPoolingType self) {
    switch (self) {
      case LlamaPoolingType.none:
        return r'none';
      case LlamaPoolingType.mean:
        return r'mean';
      case LlamaPoolingType.cls:
        return r'cls';
      case LlamaPoolingType.last:
        return r'last';
      case LlamaPoolingType.rank:
        return r'rank';
    }
  }
}

extension LlamaPoolingTypeMapperExtension on LlamaPoolingType {
  String toValue() {
    LlamaPoolingTypeMapper.ensureInitialized();
    return MapperContainer.globals.toValue<LlamaPoolingType>(this) as String;
  }
}

