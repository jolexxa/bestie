import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart';
import 'package:intentions/intentions.dart';
import 'package:meta/meta.dart';
import 'package:path/path.dart' as p;
import 'package:sandbox/sandbox.dart';
import 'package:sandbox_repository/src/sandbox_platform_model.dart';
import 'package:sandbox_repository/src/sandbox_targets.dart';

enum AccessMode { write, read }

@immutable
@model
final class ReadGrant {
  const ReadGrant(this.path, this.kind);
  final String path;
  final TargetKind kind;

  @override
  bool operator ==(Object other) =>
      other is ReadGrant && path == other.path && kind == other.kind;
  @override
  int get hashCode => Object.hash(path, kind);
}

enum GrantScope { session, persistent }

@model
sealed class AccessEvaluation {
  const AccessEvaluation();
}

@model
final class AlreadyAllowed extends AccessEvaluation {
  const AlreadyAllowed(this.path);
  final String path;
}

@model
final class AccessDenied extends AccessEvaluation {
  const AccessDenied(this.path, this.reason);
  final String path;
  final String reason;
}

@model
final class NeedsConsent extends AccessEvaluation {
  const NeedsConsent(
    this.target,
    this.shownPath, {
    this.mode = AccessMode.write,
  });
  final AccessTarget target;
  final String shownPath;
  final AccessMode mode;
}

/// A terminal result, or a provisional grant that must be finalized.
@model
sealed class GrantPreparation {
  const GrantPreparation();
}

/// The directory identity a provisional policy was approved for.
@model
final class GrantCandidate extends GrantPreparation {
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

@model
sealed class PolicyChange extends GrantPreparation {
  const PolicyChange();
}

@model
final class PolicyApplied extends PolicyChange {
  const PolicyApplied();
}

@model
final class PolicyRejected extends PolicyChange {
  const PolicyRejected(this.reason);
  final String reason;
}

/// Publication may have succeeded. Reconcile policy before allowing access.
@model
final class PublicationUnknown extends PolicyRejected {
  const PublicationUnknown(super.reason);
}

/// The current policy remains valid because reset could not start.
@model
final class ResetBlocked extends PolicyRejected {
  const ResetBlocked(super.reason);
}

/// Immutable inputs. Only validated directories enter the effective spec.
@model
final class SandboxPolicy {
  SandboxPolicy({
    required this.platform,
    required this.model,
    required this.workspace,
    required List<String> programRoots,
    required List<String> saved,
    required this.network,
    List<ReadGrant> reads = const [],
    this.scope = GrantScope.persistent,
  }) : programRoots = List.unmodifiable(programRoots),
       saved = List.unmodifiable(saved),
       reads = List.unmodifiable(reads);

  final OSPlatform platform;
  final SandboxPlatformModel model;
  final String workspace;
  final List<String> programRoots;
  final List<String> saved;
  final List<ReadGrant> reads;
  final NetworkTier network;
  final GrantScope scope;

  SandboxSpec get baseline => model.baseline(
    platform: platform,
    workspaceRoot: workspace,
    programRoots: programRoots,
    network: network,
  );

  String absolute(String raw) {
    final paths = platform.paths;
    final expanded = paths.expandHome(raw);
    if (paths.isAbsolute(expanded)) return expanded;
    return (platform.os == OSKind.windows ? p.windows : p.posix).join(
      workspace,
      expanded,
    );
  }

  String? refusal(String path, Iterable<String> protected) {
    final paths = platform.paths;
    if (paths.isFilesystemRoot(path)) return 'it is the whole filesystem';
    if (paths.isHome(path)) return 'it is the whole home directory';
    if (protected.any(
      (secret) => paths.covers(secret, path) || paths.covers(path, secret),
    )) {
      return 'it overlaps secrets the sandbox keeps from the agent';
    }
    if (platform.os == OSKind.linux &&
        const [
          '/proc',
          '/sys',
          '/dev',
          '/run',
        ].any((root) => paths.covers(root, path))) {
      return 'it is a reserved system path';
    }
    return null;
  }
}
