@TestOn('!windows')
library;

import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart';
import 'package:bestie_posix/bestie_posix.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _FakePlatform extends Fake implements OSPlatform {}

/// Builds against the host's libc and streams, so it runs on POSIX only.
void main() {
  test('defaults every dependency to the host', () {
    final platform = _FakePlatform();

    final dataSource = BestiePosixDataSource(platform: platform);

    expect(dataSource.platform, same(platform));
    expect(dataSource.captureInput(const {}), isNull);
  });
}
