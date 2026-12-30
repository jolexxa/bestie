import 'package:intentions/intentions.dart';
import 'package:sandbox/sandbox.dart';
import 'package:sandbox_repository/src/host_preparation.dart';
import 'package:sandbox_repository/src/readiness/sandbox_readiness_host.dart';
import 'package:sandbox_repository/src/readiness/sandbox_readiness_input.dart';
import 'package:sandbox_repository/src/sandbox_policy.dart';
import 'package:sandbox_repository/src/sandbox_targets.dart';

/// The directory identity a provisional policy was approved for.
@model
final class GrantCandidate {
  GrantCandidate(SandboxSpec current, this.target, this.mode)
    : spec = mode == AccessMode.write
          ? current.withWriteGrants([target.path])
          : current.withReads(
              files: {
                if (target.kind == TargetKind.file)
                  target.path: target.identity,
              },
              directories: {
                if (target.kind == TargetKind.directory)
                  target.path: target.identity,
              },
            );

  final AccessMode mode;

  final AccessTarget target;
  final SandboxSpec spec;
}

/// Mutable state shared across the readiness states.
@model
final class SandboxReadinessData {
  SandboxReadinessData({required this.host, required this.preparesHost});

  /// Does the host work each step asks for.
  final SandboxReadinessHost host;

  /// Whether the host has one-time grants to check before it can confine,
  /// so nothing may be acquired until it has been warmed up.
  final bool preparesHost;

  /// The policy the session was warmed for, once it has been.
  SandboxSetup setup = SandboxSetup.standard;
  SandboxSpec? spec;
  SandboxAcquisition? result;
  PolicyChange? resetResult;
  SandboxSpec? verified;
  GrantCandidate? candidate;

  /// Latest request received while a host operation is in flight.
  WarmUp? pending;

  /// Why the last initialization failed, while it stands failed.
  String failure = '';
  String? setupNotice;
}
