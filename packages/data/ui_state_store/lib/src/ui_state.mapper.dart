// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'ui_state.dart';

class UiStateMapper extends ClassMapperBase<UiState> {
  UiStateMapper._();

  static UiStateMapper? _instance;
  static UiStateMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = UiStateMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'UiState';

  static double? _$workspaceFraction(UiState v) => v.workspaceFraction;
  static const Field<UiState, double> _f$workspaceFraction = Field(
    'workspaceFraction',
    _$workspaceFraction,
    opt: true,
  );
  static bool? _$workspaceOpen(UiState v) => v.workspaceOpen;
  static const Field<UiState, bool> _f$workspaceOpen = Field(
    'workspaceOpen',
    _$workspaceOpen,
    opt: true,
  );
  static String? _$modelPickerFilter(UiState v) => v.modelPickerFilter;
  static const Field<UiState, String> _f$modelPickerFilter = Field(
    'modelPickerFilter',
    _$modelPickerFilter,
    opt: true,
  );

  @override
  final MappableFields<UiState> fields = const {
    #workspaceFraction: _f$workspaceFraction,
    #workspaceOpen: _f$workspaceOpen,
    #modelPickerFilter: _f$modelPickerFilter,
  };

  static UiState _instantiate(DecodingData data) {
    return UiState(
      workspaceFraction: data.dec(_f$workspaceFraction),
      workspaceOpen: data.dec(_f$workspaceOpen),
      modelPickerFilter: data.dec(_f$modelPickerFilter),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static UiState fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<UiState>(map);
  }

  static UiState fromJson(String json) {
    return ensureInitialized().decodeJson<UiState>(json);
  }
}

mixin UiStateMappable {
  String toJson() {
    return UiStateMapper.ensureInitialized().encodeJson<UiState>(
      this as UiState,
    );
  }

  Map<String, dynamic> toMap() {
    return UiStateMapper.ensureInitialized().encodeMap<UiState>(
      this as UiState,
    );
  }

  UiStateCopyWith<UiState, UiState, UiState> get copyWith =>
      _UiStateCopyWithImpl<UiState, UiState>(
        this as UiState,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return UiStateMapper.ensureInitialized().stringifyValue(this as UiState);
  }

  @override
  bool operator ==(Object other) {
    return UiStateMapper.ensureInitialized().equalsValue(
      this as UiState,
      other,
    );
  }

  @override
  int get hashCode {
    return UiStateMapper.ensureInitialized().hashValue(this as UiState);
  }
}

extension UiStateValueCopy<$R, $Out> on ObjectCopyWith<$R, UiState, $Out> {
  UiStateCopyWith<$R, UiState, $Out> get $asUiState =>
      $base.as((v, t, t2) => _UiStateCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class UiStateCopyWith<$R, $In extends UiState, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({
    double? workspaceFraction,
    bool? workspaceOpen,
    String? modelPickerFilter,
  });
  UiStateCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _UiStateCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, UiState, $Out>
    implements UiStateCopyWith<$R, UiState, $Out> {
  _UiStateCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<UiState> $mapper =
      UiStateMapper.ensureInitialized();
  @override
  $R call({
    Object? workspaceFraction = $none,
    Object? workspaceOpen = $none,
    Object? modelPickerFilter = $none,
  }) => $apply(
    FieldCopyWithData({
      if (workspaceFraction != $none) #workspaceFraction: workspaceFraction,
      if (workspaceOpen != $none) #workspaceOpen: workspaceOpen,
      if (modelPickerFilter != $none) #modelPickerFilter: modelPickerFilter,
    }),
  );
  @override
  UiState $make(CopyWithData data) => UiState(
    workspaceFraction: data.get(
      #workspaceFraction,
      or: $value.workspaceFraction,
    ),
    workspaceOpen: data.get(#workspaceOpen, or: $value.workspaceOpen),
    modelPickerFilter: data.get(
      #modelPickerFilter,
      or: $value.modelPickerFilter,
    ),
  );

  @override
  UiStateCopyWith<$R2, UiState, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _UiStateCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

