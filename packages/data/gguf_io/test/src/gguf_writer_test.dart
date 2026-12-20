import 'dart:typed_data';

import 'package:file/memory.dart';
import 'package:gguf_io/gguf_io.dart';
import 'package:gguf_io/testing.dart';
import 'package:test/test.dart';

void main() {
  late MemoryFileSystem fs;
  late GgufWriter writer;
  const split = GgufSplit(index: 1, count: 2, tensorCount: 912);

  setUp(() {
    fs = MemoryFileSystem.test();
    writer = GgufWriter(fileSystem: fs);
  });

  GgufHeader read(String path) =>
      (GgufReader(fileSystem: fs).read(path) as GgufRead).header;

  GgufHeader source({Endian endian = Endian.little, bool invalid = false}) {
    final fixture = GgufFixture(endian: endian)
      ..put('split.count', TestValue.uint16(1))
      ..put('other', TestValue.string('split.no'))
      ..put('split.tensors.count', TestValue.int32(882))
      ..put('split.no', invalid ? TestValue.uint32(0) : TestValue.uint16(0))
      ..tensor('table', [4, 4]);
    fs.file('source').writeAsBytesSync(fixture.build());
    return read('source');
  }

  GgufWriteResult write(GgufHeader header, {GgufSplit target = split}) =>
      writer.writeShard(
        source: 'source',
        destination: 'new',
        header: header,
        split: target,
      );

  for (final endian in [Endian.little, Endian.big]) {
    test('updates only the three split values in $endian byte order', () {
      final header = source(endian: endian);
      final original = fs.file('source').readAsBytesSync();
      expect(write(header), isA<GgufWritten>());
      final updated = read('new');
      expect(updated.splitIndex, 1);
      expect(updated.splitCount, 2);
      expect(updated.splitTensorCount, 912);
      expect(updated.stringValue('other'), 'split.no');
      expect(fs.file('source').readAsBytesSync(), original);
      expect(
        fs.file('new').readAsBytesSync().sublist(header.tensorDataOffset),
        original.sublist(header.tensorDataOffset),
      );
      expect(fs.file('new.part').existsSync(), isFalse);
    });
  }

  test('refuses invalid numbering and incompatible field widths', () {
    final header = source();
    for (final invalid in const [
      GgufSplit(index: 0, count: 1),
      GgufSplit(index: 2, count: 2, tensorCount: 10),
      GgufSplit(index: 0, count: 65536, tensorCount: 10),
      GgufSplit(index: 0, count: 2, tensorCount: 0),
    ]) {
      expect(write(header, target: invalid), isA<GgufInvalidSplit>());
    }
    expect(write(source(invalid: true)), isA<GgufInvalidSplit>());
    expect(fs.file('new').existsSync(), isFalse);
    expect(fs.file('new.part').existsSync(), isFalse);
  });

  test('a failed copy leaves the installed file intact', () {
    final header = source();
    fs.file('new').writeAsStringSync('existing');
    fs.file('source').deleteSync();
    expect(write(header), isA<GgufWriteFailed>());
    expect(fs.file('new').readAsStringSync(), 'existing');
  });
}
