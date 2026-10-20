import 'dart:async';

final class Counter {
  Counter({required this.step});
  final int step;
  int _value = 0;

  Stream<int> ticks(Duration every) async* {
    while (true) {
      await Future<void>.delayed(every);
      _value += step;
      yield _value;
    }
  }
}
