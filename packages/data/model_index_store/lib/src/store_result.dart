import 'package:intentions/intentions.dart';

// The read and write results the file stores share live in
// package:json_file, re-exported by the package library.

/// What moving an unusable file out of the way came to.
@model
sealed class StoreSetAsideResult {
  const StoreSetAsideResult();
}

/// The file now sits at [movedTo], and its old path is free.
@model
final class StoreSetAside extends StoreSetAsideResult {
  const StoreSetAside(this.movedTo);

  final String movedTo;
}

/// The file is still where it was.
@model
final class StoreSetAsideFailed extends StoreSetAsideResult {
  const StoreSetAsideFailed(this.reason);

  final String reason;
}

/// Whether this process may change the download ledger.
@model
sealed class LedgerLockResult {
  const LedgerLockResult();
}

/// This process holds the lock until it unlocks or exits.
@model
final class LedgerLockAcquired extends LedgerLockResult {
  const LedgerLockAcquired();
}

/// Another process holds the lock.
@model
final class LedgerLockHeld extends LedgerLockResult {
  const LedgerLockHeld();
}

/// The lock file could not be opened, so nobody can be locked out.
@model
final class LedgerLockFailed extends LedgerLockResult {
  const LedgerLockFailed(this.reason);

  final String reason;
}

@model
sealed class AssetLockResult {
  const AssetLockResult();
}

@model
final class AssetClaimed extends AssetLockResult {
  const AssetClaimed(this.release);
  final Future<void> Function() release;
}

@model
final class AssetBusy extends AssetLockResult {
  const AssetBusy();
}

@model
final class AssetLockFailed extends AssetLockResult {
  const AssetLockFailed(this.reason);
  final String reason;
}
