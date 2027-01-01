import 'dart:async';

import 'package:intentions/intentions.dart';
import 'package:sandbox/sandbox.dart';
import 'package:sandbox_repository/src/host_preparation.dart';
import 'package:sandbox_repository/src/readiness/sandbox_readiness_host.dart';
import 'package:sandbox_repository/src/readiness/sandbox_readiness_input.dart';
import 'package:sandbox_repository/src/sandbox_plan.dart';
import 'package:sandbox_repository/src/sandbox_policy.dart';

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
  GrantStage? stage;
  GrantCandidate? get candidate => stage?.candidate;

  /// Latest request received while a host operation is in flight.
  WarmUp? pending;

  /// Why the last initialization failed, while it stands failed.
  String failure = '';
  String? setupNotice;
}

/// One provisional grant owns the launch barrier until publication or rollback.
@model
final class GrantStage {
  const GrantStage(this.previous, this.candidate, this.barrier);

  final SandboxPlanned previous;
  final GrantCandidate candidate;
  final Completer<void> barrier;
}
