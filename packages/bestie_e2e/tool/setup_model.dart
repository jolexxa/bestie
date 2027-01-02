import 'dart:io';

import 'package:file/local.dart';
import 'package:file_verification/file_verification.dart';
import 'package:model_downloader/model_downloader.dart';

import '../e2e/support/gpt_oss.dart';

Future<void> main() async {
  if (Platform.environment.containsKey('CI') ||
      !(Platform.isLinux || Platform.isMacOS)) {
    stderr.writeln('Local POSIX maintainer runs only.');
    exitCode = 1;
    return;
  }
  final job = modelJob;
  stdout.writeln('GPT-OSS 20B MXFP4  ${job.targetPathFor(gptOss)}');
  await Directory(job.directory).create(recursive: true);
  if (await verified(job)) {
    stdout.writeln('Verified cached model.');
    return;
  }
  final transfer = ModelDownloader().start(job);
  final hashes = transfer.hashRequests.listen(_hash);
  final progress = transfer.progress
      .map(
        (event) =>
            '${event.phase.name} '
            '${100 * event.receivedBytes ~/ event.totalBytes}%',
      )
      .distinct()
      .listen(stdout.writeln);
  final interrupt = ProcessSignal.sigint.watch().listen(
    (_) => transfer.cancel(),
  );
  try {
    final result = await transfer.result;
    if (result is DownloadCompleted) {
      stdout.writeln('Verified GPT-OSS 20B.');
    } else {
      stderr.writeln(result is DownloadFailed ? result.message : result);
      exitCode = 1;
    }
  } finally {
    await interrupt.cancel();
    await progress.cancel();
    await hashes.cancel();
  }
}

Future<void> _hash(FileHashRequest request) async {
  try {
    request.respond(
      await const FileHasher().sha256Of(
        const LocalFileSystem().file(request.path),
        cancellation: request.cancellation,
      ),
    );
  } on FileSystemException {
    request.respond(const FileHashFailed());
  }
}
