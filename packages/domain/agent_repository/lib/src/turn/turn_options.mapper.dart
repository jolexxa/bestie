// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'turn_options.dart';

class TurnOptionsMapper extends ClassMapperBase<TurnOptions> {
  TurnOptionsMapper._();

  static TurnOptionsMapper? _instance;
  static TurnOptionsMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = TurnOptionsMapper._());
      SamplingOptionsMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'TurnOptions';

  static String _$systemPrompt(TurnOptions v) => v.systemPrompt;
  static const Field<TurnOptions, String> _f$systemPrompt = Field(
    'systemPrompt',
    _$systemPrompt,
  );
  static SamplingOptions _$sampling(TurnOptions v) => v.sampling;
  static const Field<TurnOptions, SamplingOptions> _f$sampling = Field(
    'sampling',
    _$sampling,
  );
  static String _$reasoningMode(TurnOptions v) => v.reasoningMode;
  static const Field<TurnOptions, String> _f$reasoningMode = Field(
    'reasoningMode',
    _$reasoningMode,
  );
  static String _$compactionReasoningMode(TurnOptions v) =>
      v.compactionReasoningMode;
  static const Field<TurnOptions, String> _f$compactionReasoningMode = Field(
    'compactionReasoningMode',
    _$compactionReasoningMode,
  );

  @override
  final MappableFields<TurnOptions> fields = const {
    #systemPrompt: _f$systemPrompt,
    #sampling: _f$sampling,
    #reasoningMode: _f$reasoningMode,
    #compactionReasoningMode: _f$compactionReasoningMode,
  };

  static TurnOptions _instantiate(DecodingData data) {
    return TurnOptions(
      systemPrompt: data.dec(_f$systemPrompt),
      sampling: data.dec(_f$sampling),
      reasoningMode: data.dec(_f$reasoningMode),
      compactionReasoningMode: data.dec(_f$compactionReasoningMode),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin TurnOptionsMappable {
  @override
  String toString() {
    return TurnOptionsMapper.ensureInitialized().stringifyValue(
      this as TurnOptions,
    );
  }

  @override
  bool operator ==(Object other) {
    return TurnOptionsMapper.ensureInitialized().equalsValue(
      this as TurnOptions,
      other,
    );
  }

  @override
  int get hashCode {
    return TurnOptionsMapper.ensureInitialized().hashValue(this as TurnOptions);
  }
}

