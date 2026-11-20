import 'dart:async';

import 'package:logic_blocks/logic_blocks.dart';
import 'package:server_lifecycle/src/models/server_stop_reason.dart';
import 'package:server_lifecycle/src/server/lifetime/server_lifetime_data.dart';
import 'package:server_lifecycle/src/server/lifetime/server_lifetime_input.dart';
import 'package:server_lifecycle/src/server/lifetime/server_lifetime_output.dart';

/// Keeps the server up while it has a connection. A fresh server waits
/// [startupGrace] for its first one. After that, the last one closing stops
/// it at once, or, given an [idleTimeout], once that long passes with none.
final class ServerLifetimeLogic extends LogicBlock<ServerLifetimeState> {
  ServerLifetimeLogic({required this.startupGrace, this.idleTimeout}) {
    set(ServerLifetimeData(idleTimeout: idleTimeout));
    set(AwaitingFirstState());
    set(ServingState());
    set(IdleState());
    set(DrainingState());
  }

  final Duration startupGrace;

  /// How long a server with no connection waits for one; null stops it the
  /// moment its last connection closes.
  final Duration? idleTimeout;

  ServerLifetimeData get _data => get<ServerLifetimeData>();

  @override
  Transition getInitialState() => to<AwaitingFirstState>();

  @override
  void onStart() {
    _data.countdown = Timer(startupGrace, () => input(const GraceExpired()));
  }

  @override
  void onStop() {
    _data.countdown?.cancel();
  }
}

sealed class ServerLifetimeState extends StateLogic<ServerLifetimeState> {
  ServerLifetimeData get data => get<ServerLifetimeData>();

  /// Whether a new connection is still taken on.
  bool get admits => true;

  Transition drain(ServerStopReason reason) {
    output(ShutdownCommitted(reason));
    return to<DrainingState>();
  }

  Transition onShutdownRequested(ShutdownRequested input) =>
      drain(input.reason);

  Transition firstConnection(ConnectionOpened _) {
    data.connections = 1;
    return to<ServingState>();
  }
}

/// Freshly started: nothing has connected yet, and the grace is running.
final class AwaitingFirstState extends ServerLifetimeState {
  AwaitingFirstState() {
    onExit(() => data.countdown?.cancel());
    on<ConnectionOpened>(firstConnection);
    on<GraceExpired>((_) => drain(ServerStopReason.unclaimed));
    on<ShutdownRequested>(onShutdownRequested);
  }
}

/// At least one connection is open.
final class ServingState extends ServerLifetimeState {
  ServingState() {
    on<ConnectionOpened>((_) {
      data.connections++;
      return toSelf();
    });
    on<ConnectionClosed>((_) {
      data.connections--;
      if (data.connections > 0) return toSelf();
      return data.idleTimeout == null
          ? drain(ServerStopReason.drained)
          : to<IdleState>();
    });
    on<ShutdownRequested>(onShutdownRequested);
  }
}

/// Every connection has closed, and the idle timeout is running.
final class IdleState extends ServerLifetimeState {
  IdleState() {
    onEnter(() {
      data.countdown = Timer(
        data.idleTimeout!,
        () => input(const IdleExpired()),
      );
    });
    onExit(() => data.countdown?.cancel());
    on<ConnectionOpened>(firstConnection);
    on<IdleExpired>((_) => drain(ServerStopReason.idle));
    on<ShutdownRequested>(onShutdownRequested);
  }
}

/// Shutdown is committed; connections still closing change nothing.
final class DrainingState extends ServerLifetimeState {
  @override
  bool get admits => false;
}
