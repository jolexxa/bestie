/// Exclusive, single-use connections to local speech.
library;

import 'dart:async';

import 'package:intentions/intentions.dart';
import 'package:logic_blocks/logic_blocks.dart';
import 'package:speech_client/speech_client.dart';
import 'package:speech_protocol/speech_protocol.dart';

export 'package:speech_protocol/speech_protocol.dart';
export 'src/speech_voice.dart';

part 'src/session_logic.dart';
part 'src/speech_session.dart';

@repository
class SpeechRepository {
  SpeechRepository(this._client);

  final SpeechClient _client;
  SpeechSession? _owner;
  int _nextId = 0;
  bool _disposed = false;

  Future<SpeechVerificationResult> verify(SpeechModels? models) =>
      _client.verify(models);

  /// Reserve the device before subscribing, so no startup event is lost.
  SpeechAcquisition acquire() {
    if (_disposed) return const SpeechRefused('Speech is shut down.');
    if (_owner case final owner?
        when owner.state != SpeechSessionState.closed) {
      return const SpeechRefused('Speech is in use.');
    }
    final session = _owner = _DeviceSession(_client, ++_nextId);
    return SpeechAcquired(session);
  }

  Future<void> dispose() async {
    _disposed = true;
    await _owner?.close();
  }
}
