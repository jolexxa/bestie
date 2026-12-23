import 'package:intentions/intentions.dart';
import 'package:sandbox/sandbox.dart';
import 'package:sandbox_repository/src/readiness/sandbox_readiness_host.dart';
import 'package:sandbox_repository/src/readiness/sandbox_readiness_input.dart';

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
  SandboxSpec? spec;

  /// Latest request received while a host operation is in flight.
  WarmUp? pending;

  /// Why the last initialization failed, while it stands failed.
  String failure = '';
}
