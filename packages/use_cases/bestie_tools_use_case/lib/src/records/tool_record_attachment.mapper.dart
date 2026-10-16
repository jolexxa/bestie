// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'tool_record_attachment.dart';

class ToolRecordAttachmentMapper extends ClassMapperBase<ToolRecordAttachment> {
  ToolRecordAttachmentMapper._();

  static ToolRecordAttachmentMapper? _instance;
  static ToolRecordAttachmentMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ToolRecordAttachmentMapper._());
      ToolRecordReadyMapper.ensureInitialized();
      ToolRecordReadingMapper.ensureInitialized();
      ToolRecordNoneMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'ToolRecordAttachment';

  @override
  final MappableFields<ToolRecordAttachment> fields = const {};

  static ToolRecordAttachment _instantiate(DecodingData data) {
    throw MapperException.missingConstructor('ToolRecordAttachment');
  }

  @override
  final Function instantiate = _instantiate;

  static ToolRecordAttachment fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<ToolRecordAttachment>(map);
  }

  static ToolRecordAttachment fromJson(String json) {
    return ensureInitialized().decodeJson<ToolRecordAttachment>(json);
  }
}

mixin ToolRecordAttachmentMappable {
  String toJson();
  Map<String, dynamic> toMap();
  ToolRecordAttachmentCopyWith<
    ToolRecordAttachment,
    ToolRecordAttachment,
    ToolRecordAttachment
  >
  get copyWith;
}

abstract class ToolRecordAttachmentCopyWith<
  $R,
  $In extends ToolRecordAttachment,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call();
  ToolRecordAttachmentCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class ToolRecordReadyMapper extends ClassMapperBase<ToolRecordReady> {
  ToolRecordReadyMapper._();

  static ToolRecordReadyMapper? _instance;
  static ToolRecordReadyMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ToolRecordReadyMapper._());
      ToolRecordAttachmentMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'ToolRecordReady';

  static String _$text(ToolRecordReady v) => v.text;
  static const Field<ToolRecordReady, String> _f$text = Field('text', _$text);

  @override
  final MappableFields<ToolRecordReady> fields = const {#text: _f$text};

  static ToolRecordReady _instantiate(DecodingData data) {
    return ToolRecordReady(data.dec(_f$text));
  }

  @override
  final Function instantiate = _instantiate;

  static ToolRecordReady fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<ToolRecordReady>(map);
  }

  static ToolRecordReady fromJson(String json) {
    return ensureInitialized().decodeJson<ToolRecordReady>(json);
  }
}

mixin ToolRecordReadyMappable {
  String toJson() {
    return ToolRecordReadyMapper.ensureInitialized()
        .encodeJson<ToolRecordReady>(this as ToolRecordReady);
  }

  Map<String, dynamic> toMap() {
    return ToolRecordReadyMapper.ensureInitialized().encodeMap<ToolRecordReady>(
      this as ToolRecordReady,
    );
  }

  ToolRecordReadyCopyWith<ToolRecordReady, ToolRecordReady, ToolRecordReady>
  get copyWith =>
      _ToolRecordReadyCopyWithImpl<ToolRecordReady, ToolRecordReady>(
        this as ToolRecordReady,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return ToolRecordReadyMapper.ensureInitialized().stringifyValue(
      this as ToolRecordReady,
    );
  }

  @override
  bool operator ==(Object other) {
    return ToolRecordReadyMapper.ensureInitialized().equalsValue(
      this as ToolRecordReady,
      other,
    );
  }

  @override
  int get hashCode {
    return ToolRecordReadyMapper.ensureInitialized().hashValue(
      this as ToolRecordReady,
    );
  }
}

extension ToolRecordReadyValueCopy<$R, $Out>
    on ObjectCopyWith<$R, ToolRecordReady, $Out> {
  ToolRecordReadyCopyWith<$R, ToolRecordReady, $Out> get $asToolRecordReady =>
      $base.as((v, t, t2) => _ToolRecordReadyCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class ToolRecordReadyCopyWith<$R, $In extends ToolRecordReady, $Out>
    implements ToolRecordAttachmentCopyWith<$R, $In, $Out> {
  @override
  $R call({String? text});
  ToolRecordReadyCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _ToolRecordReadyCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, ToolRecordReady, $Out>
    implements ToolRecordReadyCopyWith<$R, ToolRecordReady, $Out> {
  _ToolRecordReadyCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<ToolRecordReady> $mapper =
      ToolRecordReadyMapper.ensureInitialized();
  @override
  $R call({String? text}) =>
      $apply(FieldCopyWithData({if (text != null) #text: text}));
  @override
  ToolRecordReady $make(CopyWithData data) =>
      ToolRecordReady(data.get(#text, or: $value.text));

  @override
  ToolRecordReadyCopyWith<$R2, ToolRecordReady, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _ToolRecordReadyCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class ToolRecordReadingMapper extends ClassMapperBase<ToolRecordReading> {
  ToolRecordReadingMapper._();

  static ToolRecordReadingMapper? _instance;
  static ToolRecordReadingMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ToolRecordReadingMapper._());
      ToolRecordAttachmentMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'ToolRecordReading';

  static int _$bytes(ToolRecordReading v) => v.bytes;
  static const Field<ToolRecordReading, int> _f$bytes = Field('bytes', _$bytes);

  @override
  final MappableFields<ToolRecordReading> fields = const {#bytes: _f$bytes};

  static ToolRecordReading _instantiate(DecodingData data) {
    return ToolRecordReading(bytes: data.dec(_f$bytes));
  }

  @override
  final Function instantiate = _instantiate;

  static ToolRecordReading fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<ToolRecordReading>(map);
  }

  static ToolRecordReading fromJson(String json) {
    return ensureInitialized().decodeJson<ToolRecordReading>(json);
  }
}

mixin ToolRecordReadingMappable {
  String toJson() {
    return ToolRecordReadingMapper.ensureInitialized()
        .encodeJson<ToolRecordReading>(this as ToolRecordReading);
  }

  Map<String, dynamic> toMap() {
    return ToolRecordReadingMapper.ensureInitialized()
        .encodeMap<ToolRecordReading>(this as ToolRecordReading);
  }

  ToolRecordReadingCopyWith<
    ToolRecordReading,
    ToolRecordReading,
    ToolRecordReading
  >
  get copyWith =>
      _ToolRecordReadingCopyWithImpl<ToolRecordReading, ToolRecordReading>(
        this as ToolRecordReading,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return ToolRecordReadingMapper.ensureInitialized().stringifyValue(
      this as ToolRecordReading,
    );
  }

  @override
  bool operator ==(Object other) {
    return ToolRecordReadingMapper.ensureInitialized().equalsValue(
      this as ToolRecordReading,
      other,
    );
  }

  @override
  int get hashCode {
    return ToolRecordReadingMapper.ensureInitialized().hashValue(
      this as ToolRecordReading,
    );
  }
}

extension ToolRecordReadingValueCopy<$R, $Out>
    on ObjectCopyWith<$R, ToolRecordReading, $Out> {
  ToolRecordReadingCopyWith<$R, ToolRecordReading, $Out>
  get $asToolRecordReading => $base.as(
    (v, t, t2) => _ToolRecordReadingCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class ToolRecordReadingCopyWith<
  $R,
  $In extends ToolRecordReading,
  $Out
>
    implements ToolRecordAttachmentCopyWith<$R, $In, $Out> {
  @override
  $R call({int? bytes});
  ToolRecordReadingCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _ToolRecordReadingCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, ToolRecordReading, $Out>
    implements ToolRecordReadingCopyWith<$R, ToolRecordReading, $Out> {
  _ToolRecordReadingCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<ToolRecordReading> $mapper =
      ToolRecordReadingMapper.ensureInitialized();
  @override
  $R call({int? bytes}) =>
      $apply(FieldCopyWithData({if (bytes != null) #bytes: bytes}));
  @override
  ToolRecordReading $make(CopyWithData data) =>
      ToolRecordReading(bytes: data.get(#bytes, or: $value.bytes));

  @override
  ToolRecordReadingCopyWith<$R2, ToolRecordReading, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _ToolRecordReadingCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class ToolRecordNoneMapper extends ClassMapperBase<ToolRecordNone> {
  ToolRecordNoneMapper._();

  static ToolRecordNoneMapper? _instance;
  static ToolRecordNoneMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ToolRecordNoneMapper._());
      ToolRecordAttachmentMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'ToolRecordNone';

  @override
  final MappableFields<ToolRecordNone> fields = const {};

  static ToolRecordNone _instantiate(DecodingData data) {
    return ToolRecordNone();
  }

  @override
  final Function instantiate = _instantiate;

  static ToolRecordNone fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<ToolRecordNone>(map);
  }

  static ToolRecordNone fromJson(String json) {
    return ensureInitialized().decodeJson<ToolRecordNone>(json);
  }
}

mixin ToolRecordNoneMappable {
  String toJson() {
    return ToolRecordNoneMapper.ensureInitialized().encodeJson<ToolRecordNone>(
      this as ToolRecordNone,
    );
  }

  Map<String, dynamic> toMap() {
    return ToolRecordNoneMapper.ensureInitialized().encodeMap<ToolRecordNone>(
      this as ToolRecordNone,
    );
  }

  ToolRecordNoneCopyWith<ToolRecordNone, ToolRecordNone, ToolRecordNone>
  get copyWith => _ToolRecordNoneCopyWithImpl<ToolRecordNone, ToolRecordNone>(
    this as ToolRecordNone,
    $identity,
    $identity,
  );
  @override
  String toString() {
    return ToolRecordNoneMapper.ensureInitialized().stringifyValue(
      this as ToolRecordNone,
    );
  }

  @override
  bool operator ==(Object other) {
    return ToolRecordNoneMapper.ensureInitialized().equalsValue(
      this as ToolRecordNone,
      other,
    );
  }

  @override
  int get hashCode {
    return ToolRecordNoneMapper.ensureInitialized().hashValue(
      this as ToolRecordNone,
    );
  }
}

extension ToolRecordNoneValueCopy<$R, $Out>
    on ObjectCopyWith<$R, ToolRecordNone, $Out> {
  ToolRecordNoneCopyWith<$R, ToolRecordNone, $Out> get $asToolRecordNone =>
      $base.as((v, t, t2) => _ToolRecordNoneCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class ToolRecordNoneCopyWith<$R, $In extends ToolRecordNone, $Out>
    implements ToolRecordAttachmentCopyWith<$R, $In, $Out> {
  @override
  $R call();
  ToolRecordNoneCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _ToolRecordNoneCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, ToolRecordNone, $Out>
    implements ToolRecordNoneCopyWith<$R, ToolRecordNone, $Out> {
  _ToolRecordNoneCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<ToolRecordNone> $mapper =
      ToolRecordNoneMapper.ensureInitialized();
  @override
  $R call() => $apply(FieldCopyWithData({}));
  @override
  ToolRecordNone $make(CopyWithData data) => ToolRecordNone();

  @override
  ToolRecordNoneCopyWith<$R2, ToolRecordNone, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _ToolRecordNoneCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

