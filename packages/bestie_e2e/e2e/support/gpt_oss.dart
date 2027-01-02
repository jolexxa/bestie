import 'dart:io';

import 'package:file/local.dart';
import 'package:file_verification/file_verification.dart';
import 'package:model_downloader/model_downloader.dart';
import 'package:path/path.dart' as p;

const _revision = '21f8a86825e36be34d24601e6d5ab45e2d366f4b';
const _filename = 'gpt-oss-20b-MXFP4.gguf';
const gptOss = DownloadFile(
  url:
      'https://huggingface.co/lmstudio-community/gpt-oss-20b-GGUF/'
      'resolve/$_revision/$_filename',
  relativePath: _filename,
  bytes: 12109565632,
  sha256: '65d06d31a3977d553cb3af137b5c26b5f1e9297a6aaa29ae7caa98788cde53ab',
);

DownloadJob get modelJob {
  final env = Platform.environment;
  final home = env['HOME']!;
  final cache = Platform.isMacOS
      ? p.join(home, 'Library', 'Caches')
      : env['XDG_CACHE_HOME'] ?? p.join(home, '.cache');
  return DownloadJob(
    directory: p.join(cache, 'bestie_e2e', _revision),
    files: const [gptOss],
  );
}

Future<bool> verified(DownloadJob job) async {
  final result = await FileVerifier(job.checksums).verify(
    const LocalFileSystem().file(job.targetPathFor(gptOss)),
    bytes: gptOss.bytes,
    sha256: gptOss.sha256!,
  );
  return result is FileVerified;
}
