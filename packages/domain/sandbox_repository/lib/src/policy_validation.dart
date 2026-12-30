import 'package:intentions/intentions.dart';
import 'package:sandbox/sandbox.dart';
import 'package:sandbox_repository/src/sandbox_policy.dart';
import 'package:sandbox_repository/src/sandbox_repository.dart';
import 'package:sandbox_repository/src/sandbox_targets.dart';

/// A snapshot of the directories behind the requested policy.
@PartOf(SandboxRepository)
final class PolicyValidation {
  PolicyValidation(
    this.policy,
    this.targets,
    Iterable<AccessTarget> session,
    Map<String, AccessTarget> previous,
    Map<String, AccessTarget> sessionReads,
    Map<String, AccessTarget> knownReads,
  ) {
    final base = policy.baseline;
    for (final secret in base.deniedReads) {
      protected.add(secret);
      switch (targets.resolve(secret)) {
        case AccessTarget(:final path):
          protected.add(path);
        case TargetUnavailable(:final reason):
          refusal = 'Cannot verify protected path $secret: $reason';
      }
    }
    for (final root in base.writableRoots) {
      final target = targets.resolve(root);
      if (target is! AccessTarget ||
          target.needsCreation ||
          !targets.directory(target.path)) {
        refusal = 'Cannot verify writable directory $root';
        continue;
      }
      final reason = _unsafe(target);
      if (reason != null) refusal = 'Unsafe writable directory $root: $reason';
      roots.add(target);
    }
    for (final source in policy.saved) {
      final target = targets.resolve(source);
      final prior = previous[source];
      if (target is! AccessTarget ||
          target.needsCreation ||
          target.path != source ||
          !targets.directory(source) ||
          (prior != null && !prior.matches(target)) ||
          _unsafe(target) != null) {
        skipped.add(source);
        continue;
      }
      grants[source] = target;
    }
    for (final target in session) {
      if (!target.matches(targets.resolve(target.source)) ||
          _unsafe(target) != null) {
        skipped.add(target.path);
        continue;
      }
      grants[target.path] = target;
    }
    for (final read in [
      ...policy.reads,
      for (final target in sessionReads.values)
        ReadGrant(target.path, target.kind),
    ]) {
      final path = read.path;
      final target = targets.resolve(path);
      final prior = sessionReads[path] ?? knownReads[path];
      if (target is! AccessTarget ||
          target.needsCreation ||
          target.path != path ||
          target.kind != read.kind ||
          _unsafe(target) != null ||
          (prior != null &&
              (prior.kind != target.kind ||
                  (target.kind == TargetKind.directory &&
                      !prior.matches(target))))) {
        skipped.add(path);
        continue;
      }
      reads[path] = target;
    }
    spec = base
        .withWriteGrants(grants.keys)
        .withReads(
          files: _identities(TargetKind.file),
          directories: _identities(TargetKind.directory),
        );
  }

  final SandboxPolicy policy;
  final SandboxTargets targets;
  final protected = <String>{};
  final roots = <AccessTarget>[];
  final grants = <String, AccessTarget>{};
  final reads = <String, AccessTarget>{};

  Map<String, String> _identities(TargetKind kind) => {
    for (final target in reads.values)
      if (target.kind == kind) target.path: target.identity,
  };

  bool get filesChanged => reads.values.any(
    (target) =>
        target.kind == TargetKind.file &&
        !target.matches(targets.resolve(target.path)),
  );
  final skipped = <String>[];
  late final SandboxSpec spec;
  String? refusal;

  String? get notice => skipped.isEmpty
      ? null
      : 'Skipped unsafe or unavailable sandbox grants: ${skipped.join(', ')}';

  String? _unsafe(AccessTarget target) =>
      policy.refusal(
        policy.platform.paths.normalize(target.source),
        protected,
      ) ??
      policy.refusal(target.path, protected);

  String? verify() {
    if (refusal != null) return refusal;
    for (final target in [...roots, ...grants.values, ...reads.values]) {
      if (!target.matches(targets.resolve(target.source))) {
        return 'Sandbox directory changed: ${target.path}';
      }
    }
    for (final secret in spec.deniedReads) {
      final resolved = targets.resolve(secret);
      if (resolved is! AccessTarget || !protected.contains(resolved.path)) {
        return 'Protected path changed: $secret';
      }
    }
    return null;
  }

  AccessEvaluation evaluate(String raw, AccessMode mode) {
    final paths = policy.platform.paths;
    final source = policy.absolute(raw);
    final target = targets.resolve(source);
    if (target is TargetUnavailable) return AccessDenied(source, target.reason);
    target as AccessTarget;
    final reason = verify() ?? _unsafe(target);
    if (reason != null) return AccessDenied(target.path, reason);
    if (mode == AccessMode.read) {
      if (target.needsCreation) {
        return AccessDenied(
          target.path,
          'read access requires an existing target',
        );
      }
      if (spec.fileGrants.containsKey(target.path) ||
          [
            ...spec.readableRoots,
            ...spec.directoryGrants.keys,
          ].any((root) => paths.covers(root, target.path))) {
        return AlreadyAllowed(target.path);
      }
    } else if (!target.needsCreation && !targets.directory(target.path)) {
      return AccessDenied(target.path, 'it is not a directory');
    }
    if ([
      ...roots,
      ...grants.values,
    ].any((root) => paths.covers(root.path, target.path))) {
      return AlreadyAllowed(target.path);
    }
    return NeedsConsent(target, paths.shortenHome(target.path), mode: mode);
  }
}
