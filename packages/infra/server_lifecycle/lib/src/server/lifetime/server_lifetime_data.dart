import 'dart:async';

/// The connections a server holds, and the timer counting down while it
/// holds none.
final class ServerLifetimeData {
  ServerLifetimeData({this.idleTimeout});

  /// How long a server with no connection waits for one; null stops it the
  /// moment its last connection closes.
  final Duration? idleTimeout;

  int connections = 0;

  Timer? countdown;
}
