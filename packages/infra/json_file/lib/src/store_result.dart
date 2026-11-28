import 'package:intentions/intentions.dart';

/// What reading a stored file found.
@model
sealed class StoreReadResult<Value> {
  const StoreReadResult();
}

@model
final class StoreLoaded<Value> extends StoreReadResult<Value> {
  const StoreLoaded(this.value);

  final Value value;
}

/// Nothing has been written yet.
@model
final class StoreAbsent<Value> extends StoreReadResult<Value> {
  const StoreAbsent();
}

/// The file exists but does not hold what it should.
@model
final class StoreCorrupt<Value> extends StoreReadResult<Value> {
  const StoreCorrupt(this.reason);

  final String reason;
}

/// The file exists but could not be read.
@model
final class StoreUnreadable<Value> extends StoreReadResult<Value> {
  const StoreUnreadable(this.reason);

  final String reason;
}

/// What writing a stored file came to.
@model
sealed class StoreWriteResult {
  const StoreWriteResult();
}

@model
final class StoreWritten extends StoreWriteResult {
  const StoreWritten();
}

/// The previously stored contents, if any, are untouched.
@model
final class StoreWriteFailed extends StoreWriteResult {
  const StoreWriteFailed(this.reason);

  final String reason;
}
