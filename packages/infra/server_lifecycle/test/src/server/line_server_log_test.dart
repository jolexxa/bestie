import 'package:server_lifecycle/server_lifecycle.dart';
import 'package:test/test.dart';

void main() {
  test('writes one timestamped line per message', () {
    final lines = <String>[];
    final log = LineServerLog(lines.add, now: () => DateTime.utc(2026, 11, 19))
      ..info('Listening.')
      ..error('Gone.');

    expect(log, isA<ServerLog>());
    expect(lines, [
      '2026-11-19T00:00:00.000Z INFO Listening.',
      '2026-11-19T00:00:00.000Z ERROR Gone.',
    ]);
  });

  test('stamps lines with the time they are written by default', () {
    final lines = <String>[];
    LineServerLog(lines.add).info('Now.');

    expect(
      DateTime.parse(lines.single.split(' ').first).year,
      DateTime.now().year,
    );
  });
}
