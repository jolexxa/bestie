import 'package:sandbox/sandbox.dart';

/// The rights and inheritance on a single approved object.
enum WindowsAccess {
  /// Read and execute only this file.
  readFile,

  /// Read and execute this directory and its descendants.
  readTree,

  /// Modify files and subdirectories without granting ACL management.
  modifyTree,
}

/// A capability bound to exactly one filesystem target.
final class PlanGrant {
  /// Associates the target with its dedicated trustee.
  const PlanGrant(this.path, this.capabilitySid, this.access);

  /// Canonical target.
  final String path;

  /// Trustee attached only to approved launches.
  final String capabilitySid;

  /// Rights and inheritance on the target.
  final WindowsAccess access;
}

/// The fully-resolved per-workspace provisioning to apply.
class ProvisionPlan {
  /// Provisions [profileName], applying [grants] and the [network] tier.
  const ProvisionPlan({
    required this.profileName,
    required this.jobName,
    required this.grants,
    required this.network,
  });

  /// The session profile for this network policy.
  final String profileName;

  /// The grants to apply, already filtered of system-covered and absent paths.
  final List<PlanGrant> grants;

  /// Process tree owner for this generation.
  final String jobName;

  /// The requested network tier.
  final NetworkTier network;
}

/// A request the worker isolate handles.
sealed class ProvisionRequest {
  const ProvisionRequest();
}

/// Provision a profile and apply [plan] to it.
final class ApplyPlan extends ProvisionRequest {
  /// Applies [plan].
  const ApplyPlan(this.plan);

  /// The plan to provision and apply.
  final ProvisionPlan plan;
}

/// Grant the shared bestie-read capability broad read: [readRoots] RX
/// (inherited) to [capabilitySid], with [holes] carved out.
final class GrantSharedRead extends ProvisionRequest {
  /// Grants [readRoots] to [capabilitySid] with [holes] carved out.
  const GrantSharedRead({
    required this.capabilitySid,
    required this.readRoots,
    required this.holes,
    this.inspect = false,
  });

  /// Only collect the proposed changes.
  final bool inspect;

  /// The bestie-read capability SID (SDDL) the roots are ACL'd to.
  final String capabilitySid;

  /// The roots granted RX, inherited.
  final List<String> readRoots;

  /// The secret subpaths carved out of the granted roots.
  final List<String> holes;
}

/// A verified shared access-control entry.
final class SharedPermission {
  /// Captures the object and ownership before changing it.
  const SharedPermission(
    this.path,
    this.identity, {
    required this.recursive,
    required this.owned,
  });

  /// Canonical object.
  final String path;

  /// Volume and file index.
  final String identity;

  /// Inheritance into descendants.
  final bool recursive;

  /// True only for missing entries at inspection.
  final bool owned;
}

/// Applies or releases exactly the recorded objects.
final class ChangeShared extends ProvisionRequest {
  /// Selected entries in journal order.
  const ChangeShared(this.sid, this.entries, {required this.remove});

  /// Shared capability.
  final String sid;

  /// Changes verified before mutation.
  final List<SharedPermission> entries;

  /// Whether this is cleanup.
  final bool remove;
}

/// Reverse a prior [GrantSharedRead] — undo the holes and revoke the capability
/// from each root.
final class ReverseSharedRead extends ProvisionRequest {
  /// Reverses [readRoots] and [holes] for [capabilitySid].
  const ReverseSharedRead({
    required this.capabilitySid,
    required this.readRoots,
    required this.holes,
  });

  /// The capability SID whose grants to revoke.
  final String capabilitySid;

  /// The roots to revoke.
  final List<String> readRoots;

  /// The holes to restore.
  final List<String> holes;
}

/// Checks which parent folders still need read access to their attributes.
final class InspectAncestors extends ProvisionRequest {
  /// Inspects [paths] for [capabilitySid].
  const InspectAncestors({required this.capabilitySid, required this.paths});

  /// The bestie-read capability SID (SDDL).
  final String capabilitySid;

  /// The ancestor directories to inspect.
  final List<String> paths;
}

/// Grant [capabilitySid] attribute access on [paths] with elevation.
final class GrantAncestors extends ProvisionRequest {
  /// Grants [paths] to [capabilitySid] through an elevated [executable].
  const GrantAncestors({
    required this.capabilitySid,
    required this.paths,
    required this.executable,
    this.leadingArguments = const [],
    this.remove = false,
    this.identities = const {},
  });

  /// The bestie-read capability SID (SDDL).
  final String capabilitySid;

  /// The ancestor directories to grant.
  final List<String> paths;

  /// Expected volume and file index of each folder.
  final Map<String, String> identities;

  /// Remove tracked access.
  final bool remove;

  /// The program to run elevated.
  final String executable;

  /// Arguments ahead of the helper flag (`run <script>` from source).
  final List<String> leadingArguments;
}

/// Reclaim a workspace: revoke its write grants, drop its loopback exemption,
/// and delete its profile.
final class ReverseWorkspace extends ProvisionRequest {
  /// Reverses the workspace at [workspaceRoot] provisioned under [profileName],
  /// widened to [widenedRoots].
  const ReverseWorkspace({
    required this.profileName,
    required this.workspaceRoot,
    required this.widenedRoots,
  });

  /// The profile to derive, reverse, and delete.
  final String profileName;

  /// The workspace root whose write grant to revoke.
  final String workspaceRoot;

  /// The directories beyond the workspace whose write grants to revoke.
  final List<String> widenedRoots;
}

/// Releases a session profile without touching workspace permissions.
final class ReleaseProfile extends ProvisionRequest {
  /// Identifies the profile to retire.
  const ReleaseProfile(this.name);

  /// The session profile name.
  final String name;
}

/// Removes one independently owned capability.
final class ReleaseGrant extends ProvisionRequest {
  /// Identifies a single ACL change.
  const ReleaseGrant(this.sid, this.path);

  /// The trustee to remove.
  final String sid;

  /// The target whose permissions must be restored.
  final String path;
}

/// A response the worker isolate returns.
sealed class ProvisionResponse {
  const ProvisionResponse();
}

/// The plan was applied; the child runs as [containerSid] with [tempDir] as
/// its own temp directory. [network] is what the tier actually became, and
/// [loopbackExempted] whether an exemption was programmed.
final class ProvisionApplied extends ProvisionResponse {
  /// Provisioned as [containerSid] with [tempDir] and [network] enforcement.
  const ProvisionApplied({
    required this.containerSid,
    required this.tempDir,
    required this.network,
    required this.loopbackExempted,
  });

  /// The AppContainer package SID (SDDL).
  final String containerSid;

  /// The container's own temp directory, inside its profile folder.
  final String tempDir;

  /// What became of the requested network tier.
  final NetworkEnforcement network;

  /// Whether a loopback exemption was programmed.
  final bool loopbackExempted;
}

/// The shared read capability's roots and holes were applied.
final class SharedReadApplied extends ProvisionResponse {
  /// Applied.
  const SharedReadApplied([this.entries = const []]);

  /// Snapshot before applying changes.
  final List<SharedPermission> entries;
}

/// A prior shared-read grant, or a stale workspace, was reversed.
final class Reversed extends ProvisionResponse {
  /// Reversed.
  const Reversed();
}

/// The ancestors were inspected; [missing] lack attribute access.
final class AncestorsInspected extends ProvisionResponse {
  /// Wraps the [missing] directories.
  const AncestorsInspected(this.missing);

  /// The directories still lacking an attribute grant.
  final List<String> missing;
}

/// The elevated helper ran and every ancestor now holds its grant.
final class AncestorGrantApplied extends ProvisionResponse {
  /// Granted.
  const AncestorGrantApplied();
}

/// The user declined the elevation prompt; nothing changed.
final class AncestorGrantRefused extends ProvisionResponse {
  /// Declined.
  const AncestorGrantRefused();
}

/// Provisioning failed at [operation], for [reason].
final class ProvisionFailedResponse extends ProvisionResponse {
  /// Failed at [operation] for [reason].
  const ProvisionFailedResponse({
    required this.operation,
    required this.reason,
  });

  /// The step that failed (provision, a grant, a hole).
  final String operation;

  /// Why it failed.
  final String reason;
}
