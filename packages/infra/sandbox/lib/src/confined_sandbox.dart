import 'package:process_host/process_host.dart';
import 'package:sandbox/src/sandbox_enforcement.dart';

/// A [Sandbox] that knows what it enforces.
abstract interface class ConfinedSandbox implements Sandbox {
  /// The restrictions this sandbox holds.
  SandboxEnforcement get enforcement;
}

/// Backend-specific explanations for observed runtime failures.
abstract interface class SandboxRuntimeDiagnostics implements ConfinedSandbox {
  /// Returns a hint only when the output points to a known limitation.
  String? runtimeHint(String output);
}
