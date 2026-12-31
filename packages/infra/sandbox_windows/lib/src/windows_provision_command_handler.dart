import 'dart:async';

import 'package:file/file.dart';
import 'package:file/local.dart';
import 'package:isolate_worker/isolate_worker.dart';
import 'package:sandbox/sandbox.dart';
import 'package:sandbox_windows/src/ancestor_grant_helper.dart';
import 'package:sandbox_windows/src/provision_protocol.dart';
import 'package:sandbox_windows/src/shared_reads.dart';
import 'package:sandbox_windows/src/win32_provisioner.dart';
import 'package:sandbox_windows/src/windows_elevator.dart';
import 'package:sandbox_windows/src/windows_provisioner.dart';
import 'package:win32_dart/win32_dart.dart'
    show
        NO_INHERITANCE,
        SUB_CONTAINERS_AND_OBJECTS_INHERIT,
        fileGenericExecute,
        fileGenericRead,
        fileReadAttributes,
        windowsFileIdentity;

/// Runs the blocking AppContainer provisioning on the worker isolate.
class WindowsProvisionCommandHandler {
  /// Confines through [provisioner] when supplied; otherwise the real win32
  /// host, built lazily inside the worker isolate on first use. The container
  /// temp directory is created through [fileSystem].
  WindowsProvisionCommandHandler({
    WindowsProvisioner? provisioner,
    WindowsElevator? elevator,
    String? Function(String) identity = windowsFileIdentity,
    FileSystem fileSystem = const LocalFileSystem(),
  }) : _identity = identity,
       _provided = provisioner,
       _providedElevator = elevator,
       _fs = fileSystem;

  final WindowsProvisioner? _provided;
  final WindowsElevator? _providedElevator;
  final FileSystem _fs;
  final String? Function(String) _identity;

  WindowsProvisioner? _instance;
  WindowsProvisioner get _provisioner =>
      _instance ??= _provided ?? Win32Provisioner();

  WindowsElevator? _elevatorInstance;
  WindowsElevator get _elevator =>
      _elevatorInstance ??= _providedElevator ?? Win32Elevator();

  /// The [IsolateCommandHandler] entry point.
  FutureOr<ProvisionResponse> call(
    ProvisionRequest request, [
    IsolateRequestContext context = IsolateRequestContext.none,
  ]) => switch (request) {
    ApplyPlan(:final plan) => _apply(plan),
    ChangeShared() => _changeShared(request),
    GrantSharedRead(inspect: true) => _inspectShared(request),
    GrantSharedRead() => _grantSharedRead(request),
    ReverseSharedRead() => _reverseSharedRead(request),
    ReverseWorkspace() => _reverseWorkspace(request),
    ReleaseProfile(:final name) => _reverseProfile(name, const []),
    ReleaseGrant(:final sid, :final path) => _releaseGrant(sid, path),
    InspectAncestors(:final capabilitySid, :final paths) => _inspectAncestors(
      capabilitySid,
      paths,
    ),
    GrantAncestors() => _grantAncestors(request),
  };

  ProvisionResponse _inspectAncestors(
    String capabilitySid,
    List<String> paths,
  ) {
    final missing = <String>[];
    for (final path in paths) {
      switch (_provisioner.holdsCapability(
        capabilitySid: capabilitySid,
        path: path,
        rights: fileReadAttributes,
        inheritance: NO_INHERITANCE,
        exact: true,
      )) {
        case GrantHeld():
          break;
        case GrantMissing():
          missing.add(path);
        case GrantInspectionFailed(:final reason):
          return ProvisionFailedResponse(
            operation: 'inspect $path',
            reason: reason,
          );
      }
    }
    return AncestorsInspected(missing);
  }

  /// Runs the helper elevated, then reads the DACLs rather than trusting the
  /// exit code.
  ProvisionResponse _grantAncestors(GrantAncestors request) {
    final ran = _elevator.run(
      executable: request.executable,
      arguments: [
        ...request.leadingArguments,
        grantSandboxAncestorsFlag,
        if (request.remove) 'remove' else 'add',
        for (final path in request.paths) ...[
          path,
          request.identities[path] ?? '',
        ],
      ],
    );
    switch (ran) {
      case ElevatedRunDeclined():
        return const AncestorGrantRefused();
      case ElevatedRunFailed(:final reason):
        return ProvisionFailedResponse(operation: 'elevate', reason: reason);
      case ElevatedRunCompleted():
        final inspected = _inspectAncestors(
          request.capabilitySid,
          request.paths,
        );
        if (inspected is! AncestorsInspected) return inspected;
        final outstanding = request.remove
            ? request.paths.toSet().difference(inspected.missing.toSet())
            : inspected.missing;
        if (outstanding.isEmpty) return const AncestorGrantApplied();
        final action = request.remove ? 'remove' : 'grant';
        return ProvisionFailedResponse(
          operation: '$action ancestors',
          reason:
              'the helper ended with ${ran.exitCode} but could not $action '
              'attribute access on ${outstanding.join(', ')}',
        );
    }
  }

  ProvisionResponse _apply(ProvisionPlan plan) {
    final provisioned = _provisioner.provision(plan.profileName);
    if (provisioned is ProvisionFailed) {
      return ProvisionFailedResponse(
        operation: 'provision',
        reason: provisioned.reason,
      );
    }
    final sid = (provisioned as ProvisionSucceeded).containerSid;

    // The profile folder is the container's already; only the temp directory
    // inside it needs to exist before the child looks for it.
    final tempDir = _fs.path.join(provisioned.folder, 'AC', 'Temp');
    try {
      _fs.directory(tempDir).createSync(recursive: true);
    } on FileSystemException catch (error) {
      if (provisioned.created) _provisioner.dispose(sid);
      return ProvisionFailedResponse(
        operation: 'temp $tempDir',
        reason: error.message,
      );
    }

    final granted = <PlanGrant>[];
    ProvisionFailedResponse fail(String operation, String reason) {
      for (final grant in granted.reversed) {
        final result = _releaseGrant(grant.capabilitySid, grant.path);
        if (result is ProvisionFailedResponse) return result;
      }
      if (provisioned.created) _provisioner.dispose(sid);
      return ProvisionFailedResponse(operation: operation, reason: reason);
    }

    for (final grant in plan.grants) {
      switch (_provisioner.holds(grant)) {
        case GrantHeld():
          continue;
        case GrantInspectionFailed(:final reason):
          return fail('inspect ${grant.path}', reason);
        case GrantMissing():
          final reason = _provisioner.grant(grant);
          if (reason != null) return fail('grant ${grant.path}', reason);
          granted.add(grant);
          if (_provisioner.holds(grant) is! GrantHeld) {
            return fail('verify ${grant.path}', 'cannot confirm permission');
          }
      }
    }

    return _applied(sid, tempDir, plan.network);
  }

  GrantInspection _inspect(
    String sid,
    String path, {
    required bool recursive,
  }) => _provisioner.holdsCapability(
    capabilitySid: sid,
    path: path,
    rights: fileGenericRead | fileGenericExecute,
    exact: true,
    inheritance: recursive
        ? SUB_CONTAINERS_AND_OBJECTS_INHERIT
        : NO_INHERITANCE,
  );

  ProvisionResponse _inspectShared(GrantSharedRead request) {
    final entries = <SharedPermission>[];
    for (final target in sharedReads(_fs, request.readRoots, request.holes)) {
      final path = target.path;
      final id = _identity(path);
      if (id == null) {
        return ProvisionFailedResponse(
          operation: 'inspect $path',
          reason: 'unverified identity',
        );
      }
      final seen = _inspect(
        request.capabilitySid,
        path,
        recursive: target.recursive,
      );
      if (seen case GrantInspectionFailed(:final reason)) {
        return ProvisionFailedResponse(
          operation: 'inspect $path',
          reason: reason,
        );
      }
      entries.add(
        SharedPermission(
          path,
          id,
          recursive: target.recursive,
          owned: seen is GrantMissing,
        ),
      );
    }
    return SharedReadApplied(entries);
  }

  ProvisionResponse _changeShared(ChangeShared request) {
    for (final entry in request.entries) {
      final path = entry.path;
      ProvisionFailedResponse failed(String reason) => ProvisionFailedResponse(
        operation: 'shared access $path',
        reason: reason,
      );
      if (!entry.owned && request.remove) continue;
      final identity = _identity(path);
      if (request.remove &&
          identity == null &&
          _fs.typeSync(path, followLinks: false) ==
              FileSystemEntityType.notFound) {
        continue;
      }
      if (identity != entry.identity) return failed('object changed');
      GrantInspection inspect() =>
          _inspect(request.sid, path, recursive: entry.recursive);
      final seen = inspect();
      if (seen case GrantInspectionFailed(:final reason)) return failed(reason);
      if ((seen is GrantMissing) == request.remove) continue;
      if (!entry.owned) return failed('pre-existing permission changed');
      final reason = request.remove
          ? _provisioner.revokeCapability(
              capabilitySid: request.sid,
              path: path,
            )
          : _provisioner.grantCapability(
              capabilitySid: request.sid,
              path: path,
              rights: fileGenericRead | fileGenericExecute,
              inheritance: entry.recursive
                  ? SUB_CONTAINERS_AND_OBJECTS_INHERIT
                  : NO_INHERITANCE,
            );
      if (reason != null) return failed(reason);
      final after = inspect();
      if (_identity(path) != entry.identity ||
          (request.remove ? after is! GrantMissing : after is! GrantHeld)) {
        return failed('could not verify change');
      }
    }
    return const SharedReadApplied();
  }

  ProvisionResponse _grantSharedRead(GrantSharedRead request) {
    final granted = <String>[];
    for (final target in sharedReads(
      _fs,
      request.readRoots,
      request.holes,
    ).toList()) {
      final root = target.path;
      final inheritance = target.recursive
          ? SUB_CONTAINERS_AND_OBJECTS_INHERIT
          : NO_INHERITANCE;
      final reason = _provisioner.grantCapability(
        capabilitySid: request.capabilitySid,
        path: root,
        inheritance: inheritance,
      );
      if (reason != null) {
        for (final path in granted) {
          _provisioner.revokeCapability(
            capabilitySid: request.capabilitySid,
            path: path,
          );
        }
        return ProvisionFailedResponse(
          operation: 'shared read $root',
          reason: reason,
        );
      }
      granted.add(root);
    }
    return const SharedReadApplied();
  }

  ProvisionResponse _reverseSharedRead(ReverseSharedRead request) {
    // An empty reversal has nothing to undo, so it must not touch the native
    // provisioner — reading `_provisioner` here (even to tear off a method)
    // would build the win32 host for no reason.
    if (request.holes.isEmpty && request.readRoots.isEmpty) {
      return const Reversed();
    }
    final provisioner = _provisioner;
    for (final target in sharedReads(
      _fs,
      request.readRoots,
      request.holes,
    ).toList()) {
      final root = target.path;
      final inheritance = target.recursive
          ? SUB_CONTAINERS_AND_OBJECTS_INHERIT
          : NO_INHERITANCE;
      // A revoke walks the whole tree, so a root never granted is skipped.
      final held = provisioner.holdsCapability(
        capabilitySid: request.capabilitySid,
        path: root,
        inheritance: inheritance,
      );
      if (held is GrantMissing) continue;
      if (held case GrantInspectionFailed(:final reason)) {
        return ProvisionFailedResponse(
          operation: 'inspect $root',
          reason: reason,
        );
      }
      final reason = provisioner.revokeCapability(
        capabilitySid: request.capabilitySid,
        path: root,
      );
      if (reason != null) {
        return ProvisionFailedResponse(
          operation: 'revoke $root',
          reason: reason,
        );
      }
    }
    return const Reversed();
  }

  ProvisionResponse _reverseWorkspace(ReverseWorkspace request) =>
      _reverseProfile(request.profileName, [
        request.workspaceRoot,
        ...request.widenedRoots,
      ]);

  ProvisionResponse _releaseGrant(String sid, String path) {
    // A journal entry can precede a denied or interrupted grant.
    switch (_provisioner.holdsCapability(
      capabilitySid: sid,
      path: path,
      inheritance: NO_INHERITANCE,
    )) {
      case GrantMissing():
        return const Reversed();
      case GrantInspectionFailed(:final reason):
        return ProvisionFailedResponse(
          operation: 'inspect $path',
          reason: reason,
        );
      case GrantHeld():
        break;
    }
    final reason = _provisioner.revokeCapability(
      capabilitySid: sid,
      path: path,
    );
    return reason == null
        ? const Reversed()
        : ProvisionFailedResponse(operation: 'revoke $path', reason: reason);
  }

  ProvisionResponse _reverseProfile(String name, List<String> paths) {
    final provisioned = _provisioner.provision(name);
    if (provisioned is ProvisionFailed) {
      return ProvisionFailedResponse(
        operation: 'derive profile',
        reason: provisioned.reason,
      );
    }
    final sid = (provisioned as ProvisionSucceeded).containerSid;
    final failure = _revoke(sid, paths);
    if (failure != null) return failure;
    final reason =
        _provisioner.removeLoopback(sid) ?? _provisioner.dispose(sid);
    return reason == null
        ? const Reversed()
        : ProvisionFailedResponse(operation: 'release $name', reason: reason);
  }

  ProvisionFailedResponse? _revoke(String sid, List<String> paths) {
    for (final path in paths) {
      final reason = _provisioner.revoke(containerSid: sid, path: path);
      if (reason != null) {
        return ProvisionFailedResponse(
          operation: 'revoke $path',
          reason: reason,
        );
      }
    }
    return null;
  }

  /// The applied response for [sid], with the loopback exemption programmed
  /// for any [tier] that reaches localhost.
  ProvisionApplied _applied(String sid, String tempDir, NetworkTier tier) {
    ProvisionApplied applied(
      NetworkEnforcement network, {
      bool exempted = false,
    }) => ProvisionApplied(
      containerSid: sid,
      tempDir: tempDir,
      network: network,
      loopbackExempted: exempted,
    );
    switch (tier) {
      case NetworkTier.none:
        return applied(const NetworkConfined(NetworkTier.none));
      case NetworkTier.local:
        return switch (_provisioner.addLoopback(sid)) {
          LoopbackApplied() => applied(
            const NetworkConfined(NetworkTier.local),
            exempted: true,
          ),
          LoopbackDeveloperModeOff() => applied(
            const NetworkIneligibleForConfinement(
              NetworkTier.local,
              'loopback needs Developer Mode',
            ),
          ),
          LoopbackFailed(:final reason) => applied(
            NetworkIneligibleForConfinement(NetworkTier.local, reason),
          ),
        };
      case NetworkTier.all:
        return switch (_provisioner.addLoopback(sid)) {
          LoopbackApplied() => applied(
            const NetworkConfined(NetworkTier.all),
            exempted: true,
          ),
          LoopbackDeveloperModeOff() => applied(
            const NetworkPartiallyConfined(
              NetworkTier.all,
              'loopback',
              'localhost needs Developer Mode',
            ),
          ),
          LoopbackFailed(:final reason) => applied(
            NetworkPartiallyConfined(NetworkTier.all, 'loopback', reason),
          ),
        };
    }
  }
}
