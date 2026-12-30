import 'package:sandbox_windows/src/provision_protocol.dart';
import 'package:sandbox_windows/src/windows_provisioner.dart';
import 'package:win32_dart/win32_dart.dart';

/// The real [WindowsProvisioner], over win32_dart. Owns each provisioned
/// profile (and its SID) keyed by SID string, so the adapter can drive grants,
/// holes, and teardown through opaque strings while the native handles live and
/// die here.
class Win32Provisioner implements WindowsProvisioner {
  /// Calls through [bindings] (the real host by default).
  Win32Provisioner({WindowsBindings? bindings}) : _bindings = bindings ?? win32;

  final WindowsBindings _bindings;
  final Map<String, AppContainerProfile> _profiles = {};

  @override
  ProvisionOutcome provision(String name) {
    final result = AppContainerProfiles(
      _bindings,
    ).provision(name: name, displayName: 'bestie sandbox');
    switch (result) {
      case AppContainerProfileSucceeded(:final profile, :final created):
        final sid = profile.sid.asString();
        if (sid == null) {
          profile.close();
          return const ProvisionFailed('container SID is unprintable');
        }
        switch (profile.folder()) {
          case AppContainerFolderSucceeded(:final path):
            // A profile already live under this SID keeps its handle.
            if (_profiles.containsKey(sid)) {
              profile.close();
            } else {
              _profiles[sid] = profile;
            }
            return ProvisionSucceeded(sid, folder: path, created: created);
          case AppContainerFolderFailed(:final failure):
            profile.close();
            return ProvisionFailed(failure.toString());
        }
      case AppContainerProfileFailed(:final failure):
        return ProvisionFailed(failure.toString());
    }
  }

  @override
  String? grant(PlanGrant grant) => grantCapability(
    capabilitySid: grant.capabilitySid,
    path: grant.path,
    rights: _rights(grant.access),
    inheritance: grant.access == WindowsAccess.readFile
        ? NO_INHERITANCE
        : SUB_CONTAINERS_AND_OBJECTS_INHERIT,
  );

  // Windows splits inheritable generic rights into two entries. Use concrete
  // masks so a private grant can be verified as a single permission.
  static int _rights(WindowsAccess access) => switch (access) {
    WindowsAccess.modifyTree => fileModifyRights,
    WindowsAccess.readTree ||
    WindowsAccess.readFile => fileGenericRead | fileGenericExecute,
  };

  @override
  GrantInspection holds(PlanGrant grant) => holdsCapability(
    exact: true,
    capabilitySid: grant.capabilitySid,
    path: grant.path,
    rights: _rights(grant.access),
    inheritance: grant.access == WindowsAccess.readFile
        ? NO_INHERITANCE
        : SUB_CONTAINERS_AND_OBJECTS_INHERIT,
  );

  @override
  String? grantCapability({
    required String capabilitySid,
    required String path,
    int inheritance = SUB_CONTAINERS_AND_OBJECTS_INHERIT,
    int rights = fileReadExecuteRights,
  }) {
    final parsed = Sids(_bindings).fromString(capabilitySid);
    if (parsed is! SidSucceeded) {
      return 'unparseable capability SID $capabilitySid';
    }
    try {
      final result = Dacls(_bindings).grant(
        path: path,
        trustee: parsed.sid,
        rights: rights,
        inheritance: inheritance,
      );
      return result is DaclFailed ? result.failure.toString() : null;
    } finally {
      parsed.sid.close();
    }
  }

  @override
  GrantInspection holdsCapability({
    required String capabilitySid,
    required String path,
    bool exact = false,
    int inheritance = SUB_CONTAINERS_AND_OBJECTS_INHERIT,
    int rights = fileReadExecuteRights,
  }) {
    final parsed = Sids(_bindings).fromString(capabilitySid);
    if (parsed is! SidSucceeded) {
      return GrantInspectionFailed('unparseable capability SID $capabilitySid');
    }
    try {
      return _inspection(
        Dacls(_bindings).holds(
          path: path,
          trustee: parsed.sid,
          exact: exact,
          rights: rights,
          inheritance: inheritance,
        ),
      );
    } finally {
      parsed.sid.close();
    }
  }

  GrantInspection _inspection(DaclInspection inspection) =>
      switch (inspection) {
        DaclHeld() => const GrantHeld(),
        DaclMissing() => const GrantMissing(),
        DaclInspectionFailed(:final failure) => GrantInspectionFailed(
          failure.toString(),
        ),
      };

  @override
  String? revokeCapability({
    required String capabilitySid,
    required String path,
  }) {
    final parsed = Sids(_bindings).fromString(capabilitySid);
    if (parsed is! SidSucceeded) return 'invalid capability SID';
    try {
      return _failure(Dacls(_bindings).revoke(path: path, trustee: parsed.sid));
    } finally {
      parsed.sid.close();
    }
  }

  @override
  String? protect(String path) {
    final result = Dacls(_bindings).protect(path);
    return result is DaclFailed ? result.failure.toString() : null;
  }

  @override
  String? revoke({required String containerSid, required String path}) {
    final profile = _profiles[containerSid];
    if (profile == null) return 'missing container profile';
    final result = Dacls(_bindings).revoke(path: path, trustee: profile.sid);
    if (result case DaclFailed(failure: Win32Failure(code: 2 || 3))) {
      return null;
    }
    return _failure(result);
  }

  @override
  String? unprotect(String path) => _failure(Dacls(_bindings).unprotect(path));

  String? _failure(DaclResult result) =>
      result is DaclFailed ? result.failure.toString() : null;

  @override
  LoopbackOutcome addLoopback(String containerSid) {
    final exemptions = LoopbackExemptions(_bindings);
    final listed = exemptions.list();
    if (listed is! LoopbackExemptionListed) {
      return const LoopbackFailed('cannot inspect loopback exemptions');
    }
    final current = listed.containerSids;
    if (current.contains(containerSid)) return const LoopbackApplied();
    return switch (exemptions.replaceAll({...current, containerSid}.toList())) {
      LoopbackExemptionSet() => const LoopbackApplied(),
      LoopbackExemptionDenied() => const LoopbackDeveloperModeOff(),
      LoopbackExemptionSetFailed(:final failure) => LoopbackFailed(
        failure.toString(),
      ),
    };
  }

  @override
  String? removeLoopback(String containerSid) {
    final exemptions = LoopbackExemptions(_bindings);
    final listed = exemptions.list();
    if (listed is! LoopbackExemptionListed) {
      return 'cannot inspect loopback exemptions';
    }
    if (!listed.containerSids.contains(containerSid)) return null;
    final result = exemptions.replaceAll(
      listed.containerSids.where((sid) => sid != containerSid).toList(),
    );
    return result is LoopbackExemptionSet
        ? null
        : 'cannot remove loopback exemption';
  }

  @override
  String? dispose(String containerSid) {
    final profile = _profiles.remove(containerSid);
    if (profile == null) return null;
    try {
      return profile.delete()?.toString();
    } finally {
      profile.close();
    }
  }
}
