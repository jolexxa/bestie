import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';
import 'package:sandbox_grant_store/src/sandbox_read_grant.dart';
import 'package:sandbox_grant_store/src/sandbox_workspace_entry.dart';

part 'sandbox_grants.mapper.dart';

/// Shared setup, cached workspace permissions and live recovery entries.
/// Legacy workspace profiles remain here until migration succeeds.
@model
@MappableClass()
final class SandboxGrants with SandboxGrantsMappable {
  const SandboxGrants({
    this.read,
    this.workspaces = const [],
    this.cache = const [],
    this.sessions = const [],
    this.pendingRead,
    this.shared = const [],
    this.parents = const [],
    this.pendingParents = const [],
    this.resetting = false,
  });

  final SandboxReadGrant? read;
  final SandboxReadGrant? pendingRead;
  final List<StoredCapability> shared;
  final List<StoredCapability> parents;
  final List<StoredCapability> pendingParents;
  final bool resetting;
  final List<SandboxWorkspaceEntry> workspaces;
  final List<StoredCapability> cache;
  final List<WindowsSessionEntry> sessions;
}

/// An ACL owned by a single capability. Only workspaces have a cache date.
@model
@MappableClass()
final class StoredCapability with StoredCapabilityMappable {
  const StoredCapability({
    required this.path,
    required this.identity,
    required this.sid,
    this.lastSeen,
    this.access = StoredAccess.modifyTree,
    this.owned = true,
  });
  final String path;
  final String identity;
  final String sid;
  final DateTime? lastSeen;
  final StoredAccess access;
  final bool owned;
}

/// Everything to release if the session loses its lifetime lock.
@model
@MappableClass()
final class WindowsSessionEntry with WindowsSessionEntryMappable {
  const WindowsSessionEntry({
    required this.id,
    required this.workspaceSid,
    required this.profiles,
    required this.grants,
  });
  final int id;
  final String workspaceSid;
  final List<String> profiles;
  final List<StoredCapability> grants;
}

@MappableEnum()
enum StoredAccess { modifyTree, readTree, readObject, attributes }
