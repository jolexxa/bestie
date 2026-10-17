// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'selection_position.dart';

class SelectionPositionMapper extends ClassMapperBase<SelectionPosition> {
  SelectionPositionMapper._();

  static SelectionPositionMapper? _instance;
  static SelectionPositionMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = SelectionPositionMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'SelectionPosition';

  static int _$itemIndex(SelectionPosition v) => v.itemIndex;
  static const Field<SelectionPosition, int> _f$itemIndex = Field(
    'itemIndex',
    _$itemIndex,
  );
  static int _$subIndex(SelectionPosition v) => v.subIndex;
  static const Field<SelectionPosition, int> _f$subIndex = Field(
    'subIndex',
    _$subIndex,
  );

  @override
  final MappableFields<SelectionPosition> fields = const {
    #itemIndex: _f$itemIndex,
    #subIndex: _f$subIndex,
  };

  static SelectionPosition _instantiate(DecodingData data) {
    return SelectionPosition(
      itemIndex: data.dec(_f$itemIndex),
      subIndex: data.dec(_f$subIndex),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static SelectionPosition fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<SelectionPosition>(map);
  }

  static SelectionPosition fromJson(String json) {
    return ensureInitialized().decodeJson<SelectionPosition>(json);
  }
}

mixin SelectionPositionMappable {
  String toJson() {
    return SelectionPositionMapper.ensureInitialized()
        .encodeJson<SelectionPosition>(this as SelectionPosition);
  }

  Map<String, dynamic> toMap() {
    return SelectionPositionMapper.ensureInitialized()
        .encodeMap<SelectionPosition>(this as SelectionPosition);
  }

  SelectionPositionCopyWith<
    SelectionPosition,
    SelectionPosition,
    SelectionPosition
  >
  get copyWith =>
      _SelectionPositionCopyWithImpl<SelectionPosition, SelectionPosition>(
        this as SelectionPosition,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return SelectionPositionMapper.ensureInitialized().stringifyValue(
      this as SelectionPosition,
    );
  }

  @override
  bool operator ==(Object other) {
    return SelectionPositionMapper.ensureInitialized().equalsValue(
      this as SelectionPosition,
      other,
    );
  }

  @override
  int get hashCode {
    return SelectionPositionMapper.ensureInitialized().hashValue(
      this as SelectionPosition,
    );
  }
}

extension SelectionPositionValueCopy<$R, $Out>
    on ObjectCopyWith<$R, SelectionPosition, $Out> {
  SelectionPositionCopyWith<$R, SelectionPosition, $Out>
  get $asSelectionPosition => $base.as(
    (v, t, t2) => _SelectionPositionCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class SelectionPositionCopyWith<
  $R,
  $In extends SelectionPosition,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({int? itemIndex, int? subIndex});
  SelectionPositionCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _SelectionPositionCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, SelectionPosition, $Out>
    implements SelectionPositionCopyWith<$R, SelectionPosition, $Out> {
  _SelectionPositionCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<SelectionPosition> $mapper =
      SelectionPositionMapper.ensureInitialized();
  @override
  $R call({int? itemIndex, int? subIndex}) => $apply(
    FieldCopyWithData({
      if (itemIndex != null) #itemIndex: itemIndex,
      if (subIndex != null) #subIndex: subIndex,
    }),
  );
  @override
  SelectionPosition $make(CopyWithData data) => SelectionPosition(
    itemIndex: data.get(#itemIndex, or: $value.itemIndex),
    subIndex: data.get(#subIndex, or: $value.subIndex),
  );

  @override
  SelectionPositionCopyWith<$R2, SelectionPosition, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _SelectionPositionCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

