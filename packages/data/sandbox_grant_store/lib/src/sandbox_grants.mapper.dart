// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'sandbox_grants.dart';

class StoredAccessMapper extends EnumMapper<StoredAccess> {
  StoredAccessMapper._();

  static StoredAccessMapper? _instance;
  static StoredAccessMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = StoredAccessMapper._());
    }
    return _instance!;
  }

  static StoredAccess fromValue(dynamic value) {
    ensureInitialized();
    return MapperContainer.globals.fromValue(value);
  }

  @override
  StoredAccess decode(dynamic value) {
    switch (value) {
      case r'modifyTree':
        return StoredAccess.modifyTree;
      case r'readTree':
        return StoredAccess.readTree;
      case r'readObject':
        return StoredAccess.readObject;
      case r'attributes':
        return StoredAccess.attributes;
      default:
        throw MapperException.unknownEnumValue(value);
    }
  }

  @override
  dynamic encode(StoredAccess self) {
    switch (self) {
      case StoredAccess.modifyTree:
        return r'modifyTree';
      case StoredAccess.readTree:
        return r'readTree';
      case StoredAccess.readObject:
        return r'readObject';
      case StoredAccess.attributes:
        return r'attributes';
    }
  }
}

extension StoredAccessMapperExtension on StoredAccess {
  String toValue() {
    StoredAccessMapper.ensureInitialized();
    return MapperContainer.globals.toValue<StoredAccess>(this) as String;
  }
}

class SandboxGrantsMapper extends ClassMapperBase<SandboxGrants> {
  SandboxGrantsMapper._();

  static SandboxGrantsMapper? _instance;
  static SandboxGrantsMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = SandboxGrantsMapper._());
      SandboxReadGrantMapper.ensureInitialized();
      SandboxWorkspaceEntryMapper.ensureInitialized();
      StoredCapabilityMapper.ensureInitialized();
      WindowsSessionEntryMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'SandboxGrants';

  static SandboxReadGrant? _$read(SandboxGrants v) => v.read;
  static const Field<SandboxGrants, SandboxReadGrant> _f$read = Field(
    'read',
    _$read,
    opt: true,
  );
  static List<SandboxWorkspaceEntry> _$workspaces(SandboxGrants v) =>
      v.workspaces;
  static const Field<SandboxGrants, List<SandboxWorkspaceEntry>> _f$workspaces =
      Field('workspaces', _$workspaces, opt: true, def: const []);
  static List<StoredCapability> _$cache(SandboxGrants v) => v.cache;
  static const Field<SandboxGrants, List<StoredCapability>> _f$cache = Field(
    'cache',
    _$cache,
    opt: true,
    def: const [],
  );
  static List<WindowsSessionEntry> _$sessions(SandboxGrants v) => v.sessions;
  static const Field<SandboxGrants, List<WindowsSessionEntry>> _f$sessions =
      Field('sessions', _$sessions, opt: true, def: const []);
  static SandboxReadGrant? _$pendingRead(SandboxGrants v) => v.pendingRead;
  static const Field<SandboxGrants, SandboxReadGrant> _f$pendingRead = Field(
    'pendingRead',
    _$pendingRead,
    opt: true,
  );
  static List<StoredCapability> _$shared(SandboxGrants v) => v.shared;
  static const Field<SandboxGrants, List<StoredCapability>> _f$shared = Field(
    'shared',
    _$shared,
    opt: true,
    def: const [],
  );
  static List<StoredCapability> _$parents(SandboxGrants v) => v.parents;
  static const Field<SandboxGrants, List<StoredCapability>> _f$parents = Field(
    'parents',
    _$parents,
    opt: true,
    def: const [],
  );
  static List<StoredCapability> _$pendingParents(SandboxGrants v) =>
      v.pendingParents;
  static const Field<SandboxGrants, List<StoredCapability>> _f$pendingParents =
      Field('pendingParents', _$pendingParents, opt: true, def: const []);
  static bool _$resetting(SandboxGrants v) => v.resetting;
  static const Field<SandboxGrants, bool> _f$resetting = Field(
    'resetting',
    _$resetting,
    opt: true,
    def: false,
  );

  @override
  final MappableFields<SandboxGrants> fields = const {
    #read: _f$read,
    #workspaces: _f$workspaces,
    #cache: _f$cache,
    #sessions: _f$sessions,
    #pendingRead: _f$pendingRead,
    #shared: _f$shared,
    #parents: _f$parents,
    #pendingParents: _f$pendingParents,
    #resetting: _f$resetting,
  };

  static SandboxGrants _instantiate(DecodingData data) {
    return SandboxGrants(
      read: data.dec(_f$read),
      workspaces: data.dec(_f$workspaces),
      cache: data.dec(_f$cache),
      sessions: data.dec(_f$sessions),
      pendingRead: data.dec(_f$pendingRead),
      shared: data.dec(_f$shared),
      parents: data.dec(_f$parents),
      pendingParents: data.dec(_f$pendingParents),
      resetting: data.dec(_f$resetting),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static SandboxGrants fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<SandboxGrants>(map);
  }

  static SandboxGrants fromJson(String json) {
    return ensureInitialized().decodeJson<SandboxGrants>(json);
  }
}

mixin SandboxGrantsMappable {
  String toJson() {
    return SandboxGrantsMapper.ensureInitialized().encodeJson<SandboxGrants>(
      this as SandboxGrants,
    );
  }

  Map<String, dynamic> toMap() {
    return SandboxGrantsMapper.ensureInitialized().encodeMap<SandboxGrants>(
      this as SandboxGrants,
    );
  }

  SandboxGrantsCopyWith<SandboxGrants, SandboxGrants, SandboxGrants>
  get copyWith => _SandboxGrantsCopyWithImpl<SandboxGrants, SandboxGrants>(
    this as SandboxGrants,
    $identity,
    $identity,
  );
  @override
  String toString() {
    return SandboxGrantsMapper.ensureInitialized().stringifyValue(
      this as SandboxGrants,
    );
  }

  @override
  bool operator ==(Object other) {
    return SandboxGrantsMapper.ensureInitialized().equalsValue(
      this as SandboxGrants,
      other,
    );
  }

  @override
  int get hashCode {
    return SandboxGrantsMapper.ensureInitialized().hashValue(
      this as SandboxGrants,
    );
  }
}

extension SandboxGrantsValueCopy<$R, $Out>
    on ObjectCopyWith<$R, SandboxGrants, $Out> {
  SandboxGrantsCopyWith<$R, SandboxGrants, $Out> get $asSandboxGrants =>
      $base.as((v, t, t2) => _SandboxGrantsCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class SandboxGrantsCopyWith<$R, $In extends SandboxGrants, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  SandboxReadGrantCopyWith<$R, SandboxReadGrant, SandboxReadGrant>? get read;
  ListCopyWith<
    $R,
    SandboxWorkspaceEntry,
    SandboxWorkspaceEntryCopyWith<
      $R,
      SandboxWorkspaceEntry,
      SandboxWorkspaceEntry
    >
  >
  get workspaces;
  ListCopyWith<
    $R,
    StoredCapability,
    StoredCapabilityCopyWith<$R, StoredCapability, StoredCapability>
  >
  get cache;
  ListCopyWith<
    $R,
    WindowsSessionEntry,
    WindowsSessionEntryCopyWith<$R, WindowsSessionEntry, WindowsSessionEntry>
  >
  get sessions;
  SandboxReadGrantCopyWith<$R, SandboxReadGrant, SandboxReadGrant>?
  get pendingRead;
  ListCopyWith<
    $R,
    StoredCapability,
    StoredCapabilityCopyWith<$R, StoredCapability, StoredCapability>
  >
  get shared;
  ListCopyWith<
    $R,
    StoredCapability,
    StoredCapabilityCopyWith<$R, StoredCapability, StoredCapability>
  >
  get parents;
  ListCopyWith<
    $R,
    StoredCapability,
    StoredCapabilityCopyWith<$R, StoredCapability, StoredCapability>
  >
  get pendingParents;
  $R call({
    SandboxReadGrant? read,
    List<SandboxWorkspaceEntry>? workspaces,
    List<StoredCapability>? cache,
    List<WindowsSessionEntry>? sessions,
    SandboxReadGrant? pendingRead,
    List<StoredCapability>? shared,
    List<StoredCapability>? parents,
    List<StoredCapability>? pendingParents,
    bool? resetting,
  });
  SandboxGrantsCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _SandboxGrantsCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, SandboxGrants, $Out>
    implements SandboxGrantsCopyWith<$R, SandboxGrants, $Out> {
  _SandboxGrantsCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<SandboxGrants> $mapper =
      SandboxGrantsMapper.ensureInitialized();
  @override
  SandboxReadGrantCopyWith<$R, SandboxReadGrant, SandboxReadGrant>? get read =>
      $value.read?.copyWith.$chain((v) => call(read: v));
  @override
  ListCopyWith<
    $R,
    SandboxWorkspaceEntry,
    SandboxWorkspaceEntryCopyWith<
      $R,
      SandboxWorkspaceEntry,
      SandboxWorkspaceEntry
    >
  >
  get workspaces => ListCopyWith(
    $value.workspaces,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(workspaces: v),
  );
  @override
  ListCopyWith<
    $R,
    StoredCapability,
    StoredCapabilityCopyWith<$R, StoredCapability, StoredCapability>
  >
  get cache => ListCopyWith(
    $value.cache,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(cache: v),
  );
  @override
  ListCopyWith<
    $R,
    WindowsSessionEntry,
    WindowsSessionEntryCopyWith<$R, WindowsSessionEntry, WindowsSessionEntry>
  >
  get sessions => ListCopyWith(
    $value.sessions,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(sessions: v),
  );
  @override
  SandboxReadGrantCopyWith<$R, SandboxReadGrant, SandboxReadGrant>?
  get pendingRead =>
      $value.pendingRead?.copyWith.$chain((v) => call(pendingRead: v));
  @override
  ListCopyWith<
    $R,
    StoredCapability,
    StoredCapabilityCopyWith<$R, StoredCapability, StoredCapability>
  >
  get shared => ListCopyWith(
    $value.shared,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(shared: v),
  );
  @override
  ListCopyWith<
    $R,
    StoredCapability,
    StoredCapabilityCopyWith<$R, StoredCapability, StoredCapability>
  >
  get parents => ListCopyWith(
    $value.parents,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(parents: v),
  );
  @override
  ListCopyWith<
    $R,
    StoredCapability,
    StoredCapabilityCopyWith<$R, StoredCapability, StoredCapability>
  >
  get pendingParents => ListCopyWith(
    $value.pendingParents,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(pendingParents: v),
  );
  @override
  $R call({
    Object? read = $none,
    List<SandboxWorkspaceEntry>? workspaces,
    List<StoredCapability>? cache,
    List<WindowsSessionEntry>? sessions,
    Object? pendingRead = $none,
    List<StoredCapability>? shared,
    List<StoredCapability>? parents,
    List<StoredCapability>? pendingParents,
    bool? resetting,
  }) => $apply(
    FieldCopyWithData({
      if (read != $none) #read: read,
      if (workspaces != null) #workspaces: workspaces,
      if (cache != null) #cache: cache,
      if (sessions != null) #sessions: sessions,
      if (pendingRead != $none) #pendingRead: pendingRead,
      if (shared != null) #shared: shared,
      if (parents != null) #parents: parents,
      if (pendingParents != null) #pendingParents: pendingParents,
      if (resetting != null) #resetting: resetting,
    }),
  );
  @override
  SandboxGrants $make(CopyWithData data) => SandboxGrants(
    read: data.get(#read, or: $value.read),
    workspaces: data.get(#workspaces, or: $value.workspaces),
    cache: data.get(#cache, or: $value.cache),
    sessions: data.get(#sessions, or: $value.sessions),
    pendingRead: data.get(#pendingRead, or: $value.pendingRead),
    shared: data.get(#shared, or: $value.shared),
    parents: data.get(#parents, or: $value.parents),
    pendingParents: data.get(#pendingParents, or: $value.pendingParents),
    resetting: data.get(#resetting, or: $value.resetting),
  );

  @override
  SandboxGrantsCopyWith<$R2, SandboxGrants, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _SandboxGrantsCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class StoredCapabilityMapper extends ClassMapperBase<StoredCapability> {
  StoredCapabilityMapper._();

  static StoredCapabilityMapper? _instance;
  static StoredCapabilityMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = StoredCapabilityMapper._());
      StoredAccessMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'StoredCapability';

  static String _$path(StoredCapability v) => v.path;
  static const Field<StoredCapability, String> _f$path = Field('path', _$path);
  static String _$identity(StoredCapability v) => v.identity;
  static const Field<StoredCapability, String> _f$identity = Field(
    'identity',
    _$identity,
  );
  static String _$sid(StoredCapability v) => v.sid;
  static const Field<StoredCapability, String> _f$sid = Field('sid', _$sid);
  static DateTime? _$lastSeen(StoredCapability v) => v.lastSeen;
  static const Field<StoredCapability, DateTime> _f$lastSeen = Field(
    'lastSeen',
    _$lastSeen,
    opt: true,
  );
  static StoredAccess _$access(StoredCapability v) => v.access;
  static const Field<StoredCapability, StoredAccess> _f$access = Field(
    'access',
    _$access,
    opt: true,
    def: StoredAccess.modifyTree,
  );
  static bool _$owned(StoredCapability v) => v.owned;
  static const Field<StoredCapability, bool> _f$owned = Field(
    'owned',
    _$owned,
    opt: true,
    def: true,
  );

  @override
  final MappableFields<StoredCapability> fields = const {
    #path: _f$path,
    #identity: _f$identity,
    #sid: _f$sid,
    #lastSeen: _f$lastSeen,
    #access: _f$access,
    #owned: _f$owned,
  };

  static StoredCapability _instantiate(DecodingData data) {
    return StoredCapability(
      path: data.dec(_f$path),
      identity: data.dec(_f$identity),
      sid: data.dec(_f$sid),
      lastSeen: data.dec(_f$lastSeen),
      access: data.dec(_f$access),
      owned: data.dec(_f$owned),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static StoredCapability fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<StoredCapability>(map);
  }

  static StoredCapability fromJson(String json) {
    return ensureInitialized().decodeJson<StoredCapability>(json);
  }
}

mixin StoredCapabilityMappable {
  String toJson() {
    return StoredCapabilityMapper.ensureInitialized()
        .encodeJson<StoredCapability>(this as StoredCapability);
  }

  Map<String, dynamic> toMap() {
    return StoredCapabilityMapper.ensureInitialized()
        .encodeMap<StoredCapability>(this as StoredCapability);
  }

  StoredCapabilityCopyWith<StoredCapability, StoredCapability, StoredCapability>
  get copyWith =>
      _StoredCapabilityCopyWithImpl<StoredCapability, StoredCapability>(
        this as StoredCapability,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return StoredCapabilityMapper.ensureInitialized().stringifyValue(
      this as StoredCapability,
    );
  }

  @override
  bool operator ==(Object other) {
    return StoredCapabilityMapper.ensureInitialized().equalsValue(
      this as StoredCapability,
      other,
    );
  }

  @override
  int get hashCode {
    return StoredCapabilityMapper.ensureInitialized().hashValue(
      this as StoredCapability,
    );
  }
}

extension StoredCapabilityValueCopy<$R, $Out>
    on ObjectCopyWith<$R, StoredCapability, $Out> {
  StoredCapabilityCopyWith<$R, StoredCapability, $Out>
  get $asStoredCapability =>
      $base.as((v, t, t2) => _StoredCapabilityCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class StoredCapabilityCopyWith<$R, $In extends StoredCapability, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({
    String? path,
    String? identity,
    String? sid,
    DateTime? lastSeen,
    StoredAccess? access,
    bool? owned,
  });
  StoredCapabilityCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _StoredCapabilityCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, StoredCapability, $Out>
    implements StoredCapabilityCopyWith<$R, StoredCapability, $Out> {
  _StoredCapabilityCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<StoredCapability> $mapper =
      StoredCapabilityMapper.ensureInitialized();
  @override
  $R call({
    String? path,
    String? identity,
    String? sid,
    Object? lastSeen = $none,
    StoredAccess? access,
    bool? owned,
  }) => $apply(
    FieldCopyWithData({
      if (path != null) #path: path,
      if (identity != null) #identity: identity,
      if (sid != null) #sid: sid,
      if (lastSeen != $none) #lastSeen: lastSeen,
      if (access != null) #access: access,
      if (owned != null) #owned: owned,
    }),
  );
  @override
  StoredCapability $make(CopyWithData data) => StoredCapability(
    path: data.get(#path, or: $value.path),
    identity: data.get(#identity, or: $value.identity),
    sid: data.get(#sid, or: $value.sid),
    lastSeen: data.get(#lastSeen, or: $value.lastSeen),
    access: data.get(#access, or: $value.access),
    owned: data.get(#owned, or: $value.owned),
  );

  @override
  StoredCapabilityCopyWith<$R2, StoredCapability, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _StoredCapabilityCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class WindowsSessionEntryMapper extends ClassMapperBase<WindowsSessionEntry> {
  WindowsSessionEntryMapper._();

  static WindowsSessionEntryMapper? _instance;
  static WindowsSessionEntryMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = WindowsSessionEntryMapper._());
      StoredCapabilityMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'WindowsSessionEntry';

  static int _$id(WindowsSessionEntry v) => v.id;
  static const Field<WindowsSessionEntry, int> _f$id = Field('id', _$id);
  static String _$workspaceSid(WindowsSessionEntry v) => v.workspaceSid;
  static const Field<WindowsSessionEntry, String> _f$workspaceSid = Field(
    'workspaceSid',
    _$workspaceSid,
  );
  static List<String> _$profiles(WindowsSessionEntry v) => v.profiles;
  static const Field<WindowsSessionEntry, List<String>> _f$profiles = Field(
    'profiles',
    _$profiles,
  );
  static List<StoredCapability> _$grants(WindowsSessionEntry v) => v.grants;
  static const Field<WindowsSessionEntry, List<StoredCapability>> _f$grants =
      Field('grants', _$grants);

  @override
  final MappableFields<WindowsSessionEntry> fields = const {
    #id: _f$id,
    #workspaceSid: _f$workspaceSid,
    #profiles: _f$profiles,
    #grants: _f$grants,
  };

  static WindowsSessionEntry _instantiate(DecodingData data) {
    return WindowsSessionEntry(
      id: data.dec(_f$id),
      workspaceSid: data.dec(_f$workspaceSid),
      profiles: data.dec(_f$profiles),
      grants: data.dec(_f$grants),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static WindowsSessionEntry fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<WindowsSessionEntry>(map);
  }

  static WindowsSessionEntry fromJson(String json) {
    return ensureInitialized().decodeJson<WindowsSessionEntry>(json);
  }
}

mixin WindowsSessionEntryMappable {
  String toJson() {
    return WindowsSessionEntryMapper.ensureInitialized()
        .encodeJson<WindowsSessionEntry>(this as WindowsSessionEntry);
  }

  Map<String, dynamic> toMap() {
    return WindowsSessionEntryMapper.ensureInitialized()
        .encodeMap<WindowsSessionEntry>(this as WindowsSessionEntry);
  }

  WindowsSessionEntryCopyWith<
    WindowsSessionEntry,
    WindowsSessionEntry,
    WindowsSessionEntry
  >
  get copyWith =>
      _WindowsSessionEntryCopyWithImpl<
        WindowsSessionEntry,
        WindowsSessionEntry
      >(this as WindowsSessionEntry, $identity, $identity);
  @override
  String toString() {
    return WindowsSessionEntryMapper.ensureInitialized().stringifyValue(
      this as WindowsSessionEntry,
    );
  }

  @override
  bool operator ==(Object other) {
    return WindowsSessionEntryMapper.ensureInitialized().equalsValue(
      this as WindowsSessionEntry,
      other,
    );
  }

  @override
  int get hashCode {
    return WindowsSessionEntryMapper.ensureInitialized().hashValue(
      this as WindowsSessionEntry,
    );
  }
}

extension WindowsSessionEntryValueCopy<$R, $Out>
    on ObjectCopyWith<$R, WindowsSessionEntry, $Out> {
  WindowsSessionEntryCopyWith<$R, WindowsSessionEntry, $Out>
  get $asWindowsSessionEntry => $base.as(
    (v, t, t2) => _WindowsSessionEntryCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class WindowsSessionEntryCopyWith<
  $R,
  $In extends WindowsSessionEntry,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>> get profiles;
  ListCopyWith<
    $R,
    StoredCapability,
    StoredCapabilityCopyWith<$R, StoredCapability, StoredCapability>
  >
  get grants;
  $R call({
    int? id,
    String? workspaceSid,
    List<String>? profiles,
    List<StoredCapability>? grants,
  });
  WindowsSessionEntryCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _WindowsSessionEntryCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, WindowsSessionEntry, $Out>
    implements WindowsSessionEntryCopyWith<$R, WindowsSessionEntry, $Out> {
  _WindowsSessionEntryCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<WindowsSessionEntry> $mapper =
      WindowsSessionEntryMapper.ensureInitialized();
  @override
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>> get profiles =>
      ListCopyWith(
        $value.profiles,
        (v, t) => ObjectCopyWith(v, $identity, t),
        (v) => call(profiles: v),
      );
  @override
  ListCopyWith<
    $R,
    StoredCapability,
    StoredCapabilityCopyWith<$R, StoredCapability, StoredCapability>
  >
  get grants => ListCopyWith(
    $value.grants,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(grants: v),
  );
  @override
  $R call({
    int? id,
    String? workspaceSid,
    List<String>? profiles,
    List<StoredCapability>? grants,
  }) => $apply(
    FieldCopyWithData({
      if (id != null) #id: id,
      if (workspaceSid != null) #workspaceSid: workspaceSid,
      if (profiles != null) #profiles: profiles,
      if (grants != null) #grants: grants,
    }),
  );
  @override
  WindowsSessionEntry $make(CopyWithData data) => WindowsSessionEntry(
    id: data.get(#id, or: $value.id),
    workspaceSid: data.get(#workspaceSid, or: $value.workspaceSid),
    profiles: data.get(#profiles, or: $value.profiles),
    grants: data.get(#grants, or: $value.grants),
  );

  @override
  WindowsSessionEntryCopyWith<$R2, WindowsSessionEntry, $Out2>
  $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _WindowsSessionEntryCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

