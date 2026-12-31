import 'dart:typed_data';

import 'package:bestie/src/commands/command_host.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// The application owns process exit so active sessions can finish closing.
/// Once the terminal has restored the user's screen, queued writes can drain
/// but a late UI frame must never reach the shell.
@PartOf(CommandHost)
final class ChatTerminal implements TerminalBackend {
  ChatTerminal(this._backend);

  final TerminalBackend _backend;
  int? _exitCode;

  int get status => _exitCode ?? 0;

  @override
  void requestExit([int exitCode = 0]) {
    _exitCode ??= exitCode;
  }

  @override
  bool get isAvailable => _exitCode == null && _backend.isAvailable;

  @override
  void writeRaw(String data) {
    if (_exitCode == null) _backend.writeRaw(data);
  }

  @override
  void writeRawBytes(Uint8List bytes) {
    if (_exitCode == null) _backend.writeRawBytes(bytes);
  }

  @override
  bool get isWriteInFlight => _backend.isWriteInFlight;

  @override
  Stream<void>? get writeDrainedStream => _backend.writeDrainedStream;

  @override
  Future<void> drainOutput([Duration timeout = const Duration(seconds: 1)]) =>
      _backend.drainOutput(timeout);

  @override
  Size getSize() => _backend.getSize();

  @override
  bool get supportsSize => _backend.supportsSize;

  @override
  void notifySizeChanged(Size newSize) => _backend.notifySizeChanged(newSize);

  @override
  Stream<List<int>>? get inputStream => _backend.inputStream;

  @override
  Stream<Size>? get resizeStream => _backend.resizeStream;

  @override
  Stream<void>? get shutdownStream => _backend.shutdownStream;

  @override
  void enableRawMode() => _backend.enableRawMode();

  @override
  void disableRawMode() => _backend.disableRawMode();

  @override
  void dispose() {
    _exitCode ??= 0;
    _backend.dispose();
  }
}
