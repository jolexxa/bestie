// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'chat_column.dart';

class ChatColumnMapper extends ClassMapperBase<ChatColumn> {
  ChatColumnMapper._();

  static ChatColumnMapper? _instance;
  static ChatColumnMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ChatColumnMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'ChatColumn';

  static int _$contentLeft(ChatColumn v) => v.contentLeft;
  static const Field<ChatColumn, int> _f$contentLeft = Field(
    'contentLeft',
    _$contentLeft,
  );
  static int _$measure(ChatColumn v) => v.measure;
  static const Field<ChatColumn, int> _f$measure = Field('measure', _$measure);
  static bool _$hanging(ChatColumn v) => v.hanging;
  static const Field<ChatColumn, bool> _f$hanging = Field('hanging', _$hanging);
  static int _$bleed(ChatColumn v) => v.bleed;
  static const Field<ChatColumn, int> _f$bleed = Field(
    'bleed',
    _$bleed,
    opt: true,
    def: 0,
  );

  @override
  final MappableFields<ChatColumn> fields = const {
    #contentLeft: _f$contentLeft,
    #measure: _f$measure,
    #hanging: _f$hanging,
    #bleed: _f$bleed,
  };

  static ChatColumn _instantiate(DecodingData data) {
    return ChatColumn(
      contentLeft: data.dec(_f$contentLeft),
      measure: data.dec(_f$measure),
      hanging: data.dec(_f$hanging),
      bleed: data.dec(_f$bleed),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static ChatColumn fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<ChatColumn>(map);
  }

  static ChatColumn fromJson(String json) {
    return ensureInitialized().decodeJson<ChatColumn>(json);
  }
}

mixin ChatColumnMappable {
  String toJson() {
    return ChatColumnMapper.ensureInitialized().encodeJson<ChatColumn>(
      this as ChatColumn,
    );
  }

  Map<String, dynamic> toMap() {
    return ChatColumnMapper.ensureInitialized().encodeMap<ChatColumn>(
      this as ChatColumn,
    );
  }

  ChatColumnCopyWith<ChatColumn, ChatColumn, ChatColumn> get copyWith =>
      _ChatColumnCopyWithImpl<ChatColumn, ChatColumn>(
        this as ChatColumn,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return ChatColumnMapper.ensureInitialized().stringifyValue(
      this as ChatColumn,
    );
  }

  @override
  bool operator ==(Object other) {
    return ChatColumnMapper.ensureInitialized().equalsValue(
      this as ChatColumn,
      other,
    );
  }

  @override
  int get hashCode {
    return ChatColumnMapper.ensureInitialized().hashValue(this as ChatColumn);
  }
}

extension ChatColumnValueCopy<$R, $Out>
    on ObjectCopyWith<$R, ChatColumn, $Out> {
  ChatColumnCopyWith<$R, ChatColumn, $Out> get $asChatColumn =>
      $base.as((v, t, t2) => _ChatColumnCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class ChatColumnCopyWith<$R, $In extends ChatColumn, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({int? contentLeft, int? measure, bool? hanging, int? bleed});
  ChatColumnCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _ChatColumnCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, ChatColumn, $Out>
    implements ChatColumnCopyWith<$R, ChatColumn, $Out> {
  _ChatColumnCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<ChatColumn> $mapper =
      ChatColumnMapper.ensureInitialized();
  @override
  $R call({int? contentLeft, int? measure, bool? hanging, int? bleed}) =>
      $apply(
        FieldCopyWithData({
          if (contentLeft != null) #contentLeft: contentLeft,
          if (measure != null) #measure: measure,
          if (hanging != null) #hanging: hanging,
          if (bleed != null) #bleed: bleed,
        }),
      );
  @override
  ChatColumn $make(CopyWithData data) => ChatColumn(
    contentLeft: data.get(#contentLeft, or: $value.contentLeft),
    measure: data.get(#measure, or: $value.measure),
    hanging: data.get(#hanging, or: $value.hanging),
    bleed: data.get(#bleed, or: $value.bleed),
  );

  @override
  ChatColumnCopyWith<$R2, ChatColumn, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _ChatColumnCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

