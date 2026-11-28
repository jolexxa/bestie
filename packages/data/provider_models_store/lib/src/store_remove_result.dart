import 'package:intentions/intentions.dart';

/// What dropping a cached model list came to.
@model
sealed class StoreRemoveResult {
  const StoreRemoveResult();
}

@model
final class StoreRemoved extends StoreRemoveResult {
  const StoreRemoved();
}

/// The cached list, if any, is left where it is.
@model
final class StoreRemoveFailed extends StoreRemoveResult {
  const StoreRemoveFailed(this.reason);

  final String reason;
}
