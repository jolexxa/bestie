part of 'audio_loop.dart';

enum _RecognitionMode { streaming, monitoring }

/// Keep the beginning of an interruption while the synthesizer has the CPU.
/// A detector hit only wakes recognition. It cannot cancel a reply by itself.
final class _RecognitionInput {
  _RecognitionInput(Arena arena)
    : frame = arena<Float>(_frame),
      _history = arena<Float>(_capacity * _frame);

  // Each frame is 10 ms. Keep the preceding 400 ms and allow 960 ms of
  // blank history plus 480 ms for decoder lookahead and frame alignment.
  static const _capacity = 40;
  static const _tail = 144;
  final Pointer<Float> frame;
  final Pointer<Float> _history;
  late final Float32List _current = frame.asTypedList(_frame);
  late final Float32List _samples = _history.asTypedList(_capacity * _frame);
  int _next = 0;
  int _count = 0;
  int _remaining = 0;

  bool send(
    SpeechRecognizer recognizer,
    _RecognitionMode mode, {
    required bool speech,
  }) {
    switch (mode) {
      case _RecognitionMode.streaming:
        _remaining = 0;
      case _RecognitionMode.monitoring:
        if (speech) _remaining = _tail;
        if (_remaining == 0) {
          _remember();
          return true;
        }
        _remaining--;
    }
    while (_count > 0) {
      final oldest = (_next - _count) % _capacity;
      if (!recognizer.feed(_history + oldest * _frame, _frame)) return false;
      _count--;
    }
    return recognizer.feed(frame, _frame);
  }

  void _remember() {
    final offset = _next * _frame;
    _samples.setRange(offset, offset + _frame, _current);
    _next = (_next + 1) % _capacity;
    if (_count < _capacity) _count++;
  }

  void clear() {
    _samples.fillRange(0, _samples.length, 0);
    _remaining = 0;
    _count = 0;
    _next = 0;
  }
}
