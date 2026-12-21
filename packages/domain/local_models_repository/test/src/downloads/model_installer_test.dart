import 'package:gguf_io/gguf_io.dart';
import 'package:local_models_repository/src/downloads/download_plan.dart';
import 'package:local_models_repository/src/downloads/model_installer.dart';
import 'package:local_models_repository/src/models/gguf_assembly.dart';
import 'package:local_models_repository/src/support/gguf_file_name.dart';
import 'package:mocktail/mocktail.dart';
import 'package:model_index_store/model_index_store.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../support/download_fixtures.dart';

class _Reader extends Mock implements GgufReader {}

class _Writer extends Mock implements GgufWriter {}

const _mainHeader = GgufHeader(
  version: 3,
  isBigEndian: false,
  headerByteLength: 192,
  alignment: 32,
  metadata: {
    'general.architecture': GgufString('qwen4exp'),
    'split.no': GgufInteger(GgufValueType.uint16, 0),
    'split.count': GgufInteger(GgufValueType.uint16, 2),
    'split.tensors.count': GgufInteger(GgufValueType.int32, 2),
    'qwen4exp.embedding_length_per_layer_input': GgufInteger(
      GgufValueType.uint32,
      4,
    ),
    'qwen4exp.ple.head_offsets': GgufArray(GgufValueType.uint64, [
      GgufInteger(GgufValueType.uint64, 1),
    ]),
    'qwen4exp.ple.head_vocab_sizes': GgufArray(GgufValueType.uint64, [
      GgufInteger(GgufValueType.uint64, 3),
    ]),
  },
  tensors: [
    GgufTensorInfo(
      name: 'token_embd.weight',
      dimensions: [4, 4],
      ggmlType: 0,
      offset: 0,
    ),
  ],
);

GgufHeader _table({
  int width = 4,
  int rows = 4,
  String name = 'per_layer_token_embd.weight',
}) => GgufHeader(
  version: 3,
  isBigEndian: false,
  headerByteLength: 192,
  alignment: 32,
  metadata: const {
    'split.no': GgufInteger(GgufValueType.uint16, 0),
    'split.count': GgufInteger(GgufValueType.uint16, 1),
  },
  tensors: [
    GgufTensorInfo(
      name: name,
      dimensions: [width, rows],
      ggmlType: 0,
      offset: 0,
    ),
  ],
);

void main() {
  const main = 'Qwen4-35B-A3B-UD-IQ2_XXS-00001-of-00002.gguf';
  const table = 'Qwen4-35B-A3B-engram-IQ4_NL.gguf';
  const second = 'Qwen4-35B-A3B-UD-IQ2_XXS-00002-of-00002.gguf';
  final assembly = GgufAssembly.fromSources([
    for (final file in [main, table]) GgufFileName(file, paths: p.posix),
  ]);
  late ModelInstaller installer;
  late _Reader reader;
  late _Writer writer;
  final source = _table();

  setUpAll(() => registerFallbackValue(const GgufSplit(index: 0, count: 1)));

  setUp(() {
    reader = _Reader();
    writer = _Writer();
    installer = ModelInstaller(reader, writer);
    when(() => reader.read(main)).thenReturn(const GgufRead(_mainHeader));
    when(() => reader.read(table)).thenReturn(GgufRead(source));
  });

  void writeReturns(GgufWriteResult result) {
    when(
      () => writer.writeShard(
        source: table,
        destination: second,
        header: source,
        split: any(named: 'split'),
      ),
    ).thenReturn(result);
  }

  test('reserves the derived shard but only transfers the two sources', () {
    final record = downloadRecord(
      files: [
        for (final path in [main, table])
          DownloadRecordFile(
            path: path,
            url: 'https://hf.test/$path',
            bytes: 100,
            sha256: 'hash',
          ),
      ],
    );
    final plan =
        (DownloadPlan.of(record, modelsDir: '/models', paths: p.posix)
                as DownloadPlanned)
            .plan;
    expect(plan.paths.last, endsWith(second));
    expect(plan.job.files.map((file) => file.relativePath), [main, table]);
    expect(plan.totalBytes, 200);
    expect(plan.withRecord(record).assembly.outputs.single, plan.paths.last);
  });

  test('requests a second shard with the full tensor count', () {
    writeReturns(const GgufWritten());
    expect(installer.assemble(assembly), isA<InstallationComplete>());
    final split =
        verify(
              () => writer.writeShard(
                source: table,
                destination: second,
                header: source,
                split: captureAny(named: 'split'),
              ),
            ).captured.single
            as GgufSplit;
    expect(split.index, 1);
    expect(split.count, 2);
    expect(split.tensorCount, 2);
  });

  test('refuses unrelated tensors, wrong widths and short tables', () {
    for (final invalid in [
      _table(name: 'other'),
      _table(width: 2),
      _table(rows: 3),
    ]) {
      when(() => reader.read(table)).thenReturn(GgufRead(invalid));
      expect(installer.assemble(assembly), isA<InstallationFailed>());
    }
    verifyZeroInteractions(writer);
  });

  test('propagates header failures without attempting publication', () {
    when(
      () => reader.read(table),
    ).thenReturn(const GgufMalformed('bad header'));
    expect(
      (installer.assemble(assembly) as InstallationFailed).message,
      'bad header',
    );
    when(
      () => reader.read(main),
    ).thenReturn(const GgufUnreadable('missing file'));
    expect(
      (installer.assemble(assembly) as InstallationFailed).message,
      'missing file',
    );
    verifyZeroInteractions(writer);
  });

  test('distinguishes a malformed split from a disk failure', () {
    writeReturns(const GgufInvalidSplit());
    expect(
      (installer.assemble(assembly) as InstallationFailed).message,
      contains('split metadata'),
    );
    writeReturns(const GgufWriteFailed('disk full'));
    expect(
      (installer.assemble(assembly) as InstallationFailed).message,
      'disk full',
    );
  });

  test('ordinary models are ready without extra I/O', () async {
    final single = GgufAssembly.fromSources([
      GgufFileName('model.gguf', paths: p.posix),
    ]);
    expect(await installer.install(single), isA<InstallationComplete>());
    verifyZeroInteractions(reader);
    verifyZeroInteractions(writer);
  });
}
