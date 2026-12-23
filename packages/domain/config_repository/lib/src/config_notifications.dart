import 'dart:async';

import 'package:config_protocol/config_protocol.dart';
import 'package:config_repository/src/config_repository.dart';
import 'package:intentions/intentions.dart';

/// A single change batch with two delivery times. Immediate listeners must
/// only consume the new configuration, never write back during delivery.
@PartOf(ConfigRepository)
final class ConfigNotifications {
  final _immediate = StreamController<ConfigChange>.broadcast(sync: true);
  final _queued = StreamController<ConfigChange>.broadcast();

  Stream<ConfigChange> get immediate => _immediate.stream;
  Stream<ConfigChange> get queued => _queued.stream;

  void add(ConfigChange change) {
    if (_immediate.isClosed) return;
    _immediate.add(change);
    _queued.add(change);
  }

  Future<void> close() => Future.wait([_immediate.close(), _queued.close()]);
}
