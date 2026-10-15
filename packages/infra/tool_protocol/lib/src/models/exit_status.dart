import 'package:dart_mappable/dart_mappable.dart';

part 'exit_status.mapper.dart';

/// How a process ended.
@MappableClass(discriminatorKey: 'kind')
sealed class ExitStatus with ExitStatusMappable {
  const ExitStatus();
}

/// The process returned [code] on its own.
@MappableClass(discriminatorValue: 'code')
final class ExitedWithCode extends ExitStatus with ExitedWithCodeMappable {
  const ExitedWithCode(this.code);

  final int code;
}

/// The process was terminated by [signal].
@MappableClass(discriminatorValue: 'signal')
final class KilledBySignal extends ExitStatus with KilledBySignalMappable {
  const KilledBySignal(this.signal);

  final int signal;
}

/// The process is gone without having said how.
@MappableClass(discriminatorValue: 'unreported')
final class ExitUnreported extends ExitStatus with ExitUnreportedMappable {
  const ExitUnreported();
}
