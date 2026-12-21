sealed class ConfigCommitResult {
  const ConfigCommitResult();
}

final class ConfigCommitted extends ConfigCommitResult {
  const ConfigCommitted();
}

final class ConfigCommitFailed extends ConfigCommitResult {
  const ConfigCommitFailed(this.message);
  static const readOnly = ConfigCommitFailed('Settings are read-only.');
  static const write = ConfigCommitFailed(
    'Could not write settings. Check disk space and permissions, then retry.',
  );
  final String message;
}
