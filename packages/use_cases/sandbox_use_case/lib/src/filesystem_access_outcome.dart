import 'package:intentions/intentions.dart';

/// What came of an agent asking for filesystem access.
@model
sealed class FilesystemAccessOutcome {
  const FilesystemAccessOutcome(this.path);

  /// The path asked for, normalized and absolute.
  final String path;
}

/// The user allowed it: the grant is saved and the next program runs under it.
@model
final class FilesystemAccessGranted extends FilesystemAccessOutcome {
  const FilesystemAccessGranted(super.path);
}

/// The request was withdrawn before publication.
@model
final class FilesystemAccessWithdrawn extends FilesystemAccessOutcome {
  const FilesystemAccessWithdrawn(super.path);
}

/// The user refused this request.
@model
final class FilesystemAccessDeclined extends FilesystemAccessOutcome {
  const FilesystemAccessDeclined(super.path);
}

/// Nothing to ask: the sandbox is off or already lets programs write there.
@model
final class FilesystemAccessAlreadyAllowed extends FilesystemAccessOutcome {
  const FilesystemAccessAlreadyAllowed(super.path);
}

/// Never put to the user: the directory is not one the sandbox will open.
@model
final class FilesystemAccessRefused extends FilesystemAccessOutcome {
  const FilesystemAccessRefused(super.path, this.reason);

  final String reason;
}

/// Approval failed. A retry requires fresh consent.
@model
final class FilesystemAccessFailed extends FilesystemAccessOutcome {
  const FilesystemAccessFailed(super.path, this.reason);

  final String reason;
}
