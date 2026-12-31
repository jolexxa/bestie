import 'package:process_host/process_host.dart';
import 'package:sandbox/src/confined_sandbox.dart';
import 'package:sandbox/src/sandbox_enforcement.dart';
import 'package:sandbox/src/sandbox_spec.dart';
import 'package:sandbox/src/suspicion.dart';

/// Most specific evidence available for a failed operation.
enum SandboxCause {
  /// Reading or executing a target.
  read,

  /// Modifying a target.
  write,

  /// A denial without a known operation.
  ambiguous,

  /// A restricted network operation.
  network,

  /// A platform limitation observed by the backend.
  runtime,
}

/// A possible cause and its supporting output or backend explanation.
class SandboxDiagnostic {
  /// Associates an operation with its evidence.
  const SandboxDiagnostic(this.cause, this.evidence);

  /// Operation implicated by the output.
  final SandboxCause cause;

  /// Evidence for the advisory.
  final String evidence;
}

/// Diagnoses which live restrictions could explain a confined process failure.
class SandboxSuspector {
  /// Const so a caller can compose it once.
  const SandboxSuspector();

  /// Classifies evidence without treating every permission error as a write.
  SandboxDiagnostic? diagnose({
    required ProcessExit exit,
    required ConfinedSandbox sandbox,
    required String output,
  }) {
    if (exit case ProcessExited(code: 0)) return null;
    if (sandbox is SandboxRuntimeDiagnostics) {
      final hint = sandbox.runtimeHint(output);
      if (hint != null) return SandboxDiagnostic(SandboxCause.runtime, hint);
    }
    if (exit is ProcessSignaled) return null;
    final evidence = suspect(
      exit: exit,
      sandbox: sandbox,
      output: output.split('\n'),
    );
    SandboxDiagnostic? fallback;
    for (final item in evidence) {
      for (final line in item.evidence) {
        final text = line.toLowerCase();
        switch (item.dimension) {
          case SandboxDimension.filesystemWrite:
            if (_write.hasMatch(text)) {
              return SandboxDiagnostic(SandboxCause.write, line);
            }
          case SandboxDimension.filesystemRead:
            if (_read.hasMatch(text)) {
              return SandboxDiagnostic(SandboxCause.read, line);
            }
          case SandboxDimension.network:
            return SandboxDiagnostic(SandboxCause.network, line);
        }
        fallback ??= SandboxDiagnostic(SandboxCause.ambiguous, line);
      }
    }
    return fallback;
  }

  static final _write = RegExp(
    r'^(?:mkdir|touch|rm|unlink|rmdir):|\b(?:erofs|read-only file system|cannot create|failed to write|for writing)\b',
  );
  static final _read = RegExp(
    r'^(?:cat|ls|head|tail):|\b(?:cannot read|failed to read|for reading|opendir|scandir)\b',
  );

  /// Every live restriction that could explain [exit], with the [output]
  /// lines consistent with it.
  List<SandboxSuspicion> suspect({
    required ProcessExit exit,
    required Sandbox? sandbox,
    required List<String> output,
  }) {
    if (exit case ProcessExited(code: 0)) return const [];
    if (sandbox is! ConfinedSandbox) return const [];

    final enforcement = sandbox.enforcement;
    final lines = output.map((line) => line.toLowerCase()).toList();

    return [
      for (final dimension in SandboxDimension.values)
        if (_isLive(dimension, enforcement))
          SandboxSuspicion(
            dimension: dimension,
            evidence: _evidenceFor(dimension, output, lines),
          ),
    ];
  }
}

bool _isLive(SandboxDimension dimension, SandboxEnforcement enforcement) =>
    switch (dimension) {
      SandboxDimension.filesystemRead => enforcement.enforced.contains(
        SandboxCapability.filesystemRead,
      ),
      SandboxDimension.filesystemWrite => enforcement.enforced.contains(
        SandboxCapability.filesystemWrite,
      ),
      SandboxDimension.network => switch (enforcement.network) {
        NetworkConfined(:final tier) => tier != NetworkTier.all,
        // `all` minus loopback still blocks localhost, so it can explain a
        // failure; an ineligible tier confined nothing, so it cannot.
        NetworkPartiallyConfined() => true,
        NetworkIneligibleForConfinement() => false,
      },
    };

/// [lowered] is [output] pre-folded, so the markers match case-insensitively
/// while the evidence keeps the child's own wording.
List<String> _evidenceFor(
  SandboxDimension dimension,
  List<String> output,
  List<String> lowered,
) {
  final markers = _markers[dimension]!;
  return [
    for (var i = 0; i < output.length; i++)
      if (markers.any(lowered[i].contains)) output[i],
  ];
}

const _denialMarkers = [
  'permission denied',
  'operation not permitted',
  'access is denied',
  'eacces',
  'eperm',
];

const Map<SandboxDimension, List<String>> _markers = {
  SandboxDimension.filesystemRead: _denialMarkers,
  SandboxDimension.filesystemWrite: [
    ..._denialMarkers,
    'read-only file system',
    'erofs',
  ],
  SandboxDimension.network: [
    'network is unreachable',
    'connection refused',
    'could not resolve host',
    'temporary failure in name resolution',
    'enetunreach',
    'econnrefused',
  ],
};
