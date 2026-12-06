// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'provider_roster_entry.dart';

class ProviderRosterEntryMapper extends ClassMapperBase<ProviderRosterEntry> {
  ProviderRosterEntryMapper._();

  static ProviderRosterEntryMapper? _instance;
  static ProviderRosterEntryMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ProviderRosterEntryMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'ProviderRosterEntry';

  static String _$id(ProviderRosterEntry v) => v.id;
  static const Field<ProviderRosterEntry, String> _f$id = Field('id', _$id);
  static String _$displayName(ProviderRosterEntry v) => v.displayName;
  static const Field<ProviderRosterEntry, String> _f$displayName = Field(
    'displayName',
    _$displayName,
  );
  static ProviderAvailability _$availability(ProviderRosterEntry v) =>
      v.availability;
  static const Field<ProviderRosterEntry, ProviderAvailability>
  _f$availability = Field('availability', _$availability);

  @override
  final MappableFields<ProviderRosterEntry> fields = const {
    #id: _f$id,
    #displayName: _f$displayName,
    #availability: _f$availability,
  };

  static ProviderRosterEntry _instantiate(DecodingData data) {
    return ProviderRosterEntry(
      id: data.dec(_f$id),
      displayName: data.dec(_f$displayName),
      availability: data.dec(_f$availability),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin ProviderRosterEntryMappable {
  @override
  String toString() {
    return ProviderRosterEntryMapper.ensureInitialized().stringifyValue(
      this as ProviderRosterEntry,
    );
  }

  @override
  bool operator ==(Object other) {
    return ProviderRosterEntryMapper.ensureInitialized().equalsValue(
      this as ProviderRosterEntry,
      other,
    );
  }

  @override
  int get hashCode {
    return ProviderRosterEntryMapper.ensureInitialized().hashValue(
      this as ProviderRosterEntry,
    );
  }
}

