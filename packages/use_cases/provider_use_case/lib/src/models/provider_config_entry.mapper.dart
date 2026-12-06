// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'provider_config_entry.dart';

class ProviderEditorKindMapper extends EnumMapper<ProviderEditorKind> {
  ProviderEditorKindMapper._();

  static ProviderEditorKindMapper? _instance;
  static ProviderEditorKindMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ProviderEditorKindMapper._());
    }
    return _instance!;
  }

  static ProviderEditorKind fromValue(dynamic value) {
    ensureInitialized();
    return MapperContainer.globals.fromValue(value);
  }

  @override
  ProviderEditorKind decode(dynamic value) {
    switch (value) {
      case r'local':
        return ProviderEditorKind.local;
      case r'openRouter':
        return ProviderEditorKind.openRouter;
      case r'fireworks':
        return ProviderEditorKind.fireworks;
      case r'genericEndpoint':
        return ProviderEditorKind.genericEndpoint;
      default:
        throw MapperException.unknownEnumValue(value);
    }
  }

  @override
  dynamic encode(ProviderEditorKind self) {
    switch (self) {
      case ProviderEditorKind.local:
        return r'local';
      case ProviderEditorKind.openRouter:
        return r'openRouter';
      case ProviderEditorKind.fireworks:
        return r'fireworks';
      case ProviderEditorKind.genericEndpoint:
        return r'genericEndpoint';
    }
  }
}

extension ProviderEditorKindMapperExtension on ProviderEditorKind {
  String toValue() {
    ProviderEditorKindMapper.ensureInitialized();
    return MapperContainer.globals.toValue<ProviderEditorKind>(this) as String;
  }
}

class ProviderConfigEntryMapper extends ClassMapperBase<ProviderConfigEntry> {
  ProviderConfigEntryMapper._();

  static ProviderConfigEntryMapper? _instance;
  static ProviderConfigEntryMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ProviderConfigEntryMapper._());
      ProviderEditorKindMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'ProviderConfigEntry';

  static String _$id(ProviderConfigEntry v) => v.id;
  static const Field<ProviderConfigEntry, String> _f$id = Field('id', _$id);
  static String _$displayName(ProviderConfigEntry v) => v.displayName;
  static const Field<ProviderConfigEntry, String> _f$displayName = Field(
    'displayName',
    _$displayName,
  );
  static ProviderEditorKind _$kind(ProviderConfigEntry v) => v.kind;
  static const Field<ProviderConfigEntry, ProviderEditorKind> _f$kind = Field(
    'kind',
    _$kind,
  );
  static ProviderAvailability _$availability(ProviderConfigEntry v) =>
      v.availability;
  static const Field<ProviderConfigEntry, ProviderAvailability>
  _f$availability = Field('availability', _$availability);
  static Uri? _$baseUrl(ProviderConfigEntry v) => v.baseUrl;
  static const Field<ProviderConfigEntry, Uri> _f$baseUrl = Field(
    'baseUrl',
    _$baseUrl,
    opt: true,
  );
  static bool _$hasApiKey(ProviderConfigEntry v) => v.hasApiKey;
  static const Field<ProviderConfigEntry, bool> _f$hasApiKey = Field(
    'hasApiKey',
    _$hasApiKey,
    opt: true,
    def: false,
  );

  @override
  final MappableFields<ProviderConfigEntry> fields = const {
    #id: _f$id,
    #displayName: _f$displayName,
    #kind: _f$kind,
    #availability: _f$availability,
    #baseUrl: _f$baseUrl,
    #hasApiKey: _f$hasApiKey,
  };

  static ProviderConfigEntry _instantiate(DecodingData data) {
    return ProviderConfigEntry(
      id: data.dec(_f$id),
      displayName: data.dec(_f$displayName),
      kind: data.dec(_f$kind),
      availability: data.dec(_f$availability),
      baseUrl: data.dec(_f$baseUrl),
      hasApiKey: data.dec(_f$hasApiKey),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin ProviderConfigEntryMappable {
  @override
  String toString() {
    return ProviderConfigEntryMapper.ensureInitialized().stringifyValue(
      this as ProviderConfigEntry,
    );
  }

  @override
  bool operator ==(Object other) {
    return ProviderConfigEntryMapper.ensureInitialized().equalsValue(
      this as ProviderConfigEntry,
      other,
    );
  }

  @override
  int get hashCode {
    return ProviderConfigEntryMapper.ensureInitialized().hashValue(
      this as ProviderConfigEntry,
    );
  }
}

class ProviderConfigSnapshotMapper
    extends ClassMapperBase<ProviderConfigSnapshot> {
  ProviderConfigSnapshotMapper._();

  static ProviderConfigSnapshotMapper? _instance;
  static ProviderConfigSnapshotMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ProviderConfigSnapshotMapper._());
      ProviderConfigEntryMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'ProviderConfigSnapshot';

  static List<ProviderConfigEntry> _$entries(ProviderConfigSnapshot v) =>
      v.entries;
  static const Field<ProviderConfigSnapshot, List<ProviderConfigEntry>>
  _f$entries = Field('entries', _$entries);
  static String? _$selectedProviderId(ProviderConfigSnapshot v) =>
      v.selectedProviderId;
  static const Field<ProviderConfigSnapshot, String> _f$selectedProviderId =
      Field('selectedProviderId', _$selectedProviderId, opt: true);

  @override
  final MappableFields<ProviderConfigSnapshot> fields = const {
    #entries: _f$entries,
    #selectedProviderId: _f$selectedProviderId,
  };

  static ProviderConfigSnapshot _instantiate(DecodingData data) {
    return ProviderConfigSnapshot(
      data.dec(_f$entries),
      selectedProviderId: data.dec(_f$selectedProviderId),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin ProviderConfigSnapshotMappable {
  @override
  String toString() {
    return ProviderConfigSnapshotMapper.ensureInitialized().stringifyValue(
      this as ProviderConfigSnapshot,
    );
  }

  @override
  bool operator ==(Object other) {
    return ProviderConfigSnapshotMapper.ensureInitialized().equalsValue(
      this as ProviderConfigSnapshot,
      other,
    );
  }

  @override
  int get hashCode {
    return ProviderConfigSnapshotMapper.ensureInitialized().hashValue(
      this as ProviderConfigSnapshot,
    );
  }
}

