import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:bestie_edit/src/models/edit_reply.dart';
import 'package:bestie_edit/src/models/edit_request.dart';
import 'package:bestie_edit/src/models/edit_run.dart';
import 'package:bestie_edit/src/models/image_read.dart';
import 'package:process_host/process_host.dart';

/// Runs the `bestie_edit` program at [path] through [host], one request per
/// process: the request goes in as JSON on stdin, the reply comes back as
/// JSON on stdout.
class EditProgram {
  const EditProgram({
    required this.host,
    required this.path,
    this.environment = const {},
  });

  final ProcessHost host;

  /// Absolute path of the `bestie_edit` executable.
  final String path;

  /// The environment each run is given.
  final Map<String, String> environment;

  /// Performs [request], confined by [sandbox] when one is given.
  Future<EditRun> run(EditRequest request, {Sandbox? sandbox}) async =>
      switch (host.piped(
        executable: path,
        environment: environment,
        sandbox: sandbox,
      )) {
        ProcessSpawnFailed(:final failure) => EditProgramNotStarted(failure),
        ProcessSpawnSucceeded(:final process) => await _converse(
          process,
          request,
        ),
      };

  Future<ImageReadResult> readImage(
    String source, {
    required int limit,
    required Future<void> cancelled,
    void Function(int, int)? onProgress,
    Sandbox? sandbox,
  }) async {
    final spawn = host.piped(
      executable: path,
      environment: environment,
      sandbox: sandbox,
    );
    if (spawn is! ProcessSpawnSucceeded) {
      return const ImageReadFailed(ImageReadFailure.io);
    }
    final process = spawn.process;
    var finished = false;
    ImageReadFailure? failure;
    Future<void> stop(ImageReadFailure reason) async {
      if (finished || failure != null) return;
      failure = reason;
      await process.kill(force: true);
    }

    unawaited(cancelled.then((_) => stop(ImageReadFailure.cancelled)));
    final bytes = BytesBuilder(copy: false);
    int? length;
    var reported = 0;
    void report() {
      final total = length;
      if (total == null ||
          bytes.length <= reported ||
          bytes.length > total ||
          failure != null) {
        return;
      }
      if (bytes.length < total && bytes.length - reported < 256 * 1024) return;
      reported = bytes.length;
      onProgress?.call(reported, total);
    }

    Future<void> readSize() async {
      final header = BytesBuilder();
      await for (final chunk in process.stderr) {
        if (length != null || header.length >= 24) continue;
        header.add(chunk.take(24 - header.length).toList());
        final line = String.fromCharCodes(header.toBytes());
        if (line.startsWith('size ') && line.endsWith('\n')) {
          final size = int.tryParse(line.substring(5).trim());
          if (size != null && size > 0 && size <= limit) length = size;
          report();
        }
      }
    }

    Future<void> collect() async {
      await for (final chunk in process.stdout) {
        if (failure != null) continue;
        if (chunk.length > limit - bytes.length) {
          await stop(ImageReadFailure.tooLarge);
        } else {
          bytes.add(chunk);
          report();
        }
      }
    }

    Future<void> write() async {
      process.writeString(jsonEncode({'action': 'readImage', 'path': source}));
      await process.closeStdin();
    }

    try {
      await Future.wait([
        collect(),
        readSize(),
        write(),
      ], eagerError: true);
      final exit = await process.exit;
      if (failure case final reason?) return ImageReadFailed(reason);
      return switch (exit) {
        ProcessExited(code: 0) => ImageBytes(bytes.takeBytes()),
        ProcessExited(code: 10) => const ImageReadFailed(
          ImageReadFailure.missing,
        ),
        ProcessExited(code: 11) => const ImageReadFailed(
          ImageReadFailure.denied,
        ),
        ProcessExited(code: 12) => const ImageReadFailed(
          ImageReadFailure.nonRegular,
        ),
        ProcessExited(code: 13) => const ImageReadFailed(
          ImageReadFailure.tooLarge,
        ),
        _ => const ImageReadFailed(ImageReadFailure.io),
      };
    } on Object {
      await stop(ImageReadFailure.io);
      await process.exit;
      return ImageReadFailed(failure!);
    } finally {
      finished = true;
      await process.close();
    }
  }

  Future<EditRun> _converse(RunningProcess process, EditRequest request) async {
    final stdout = _collect(process.stdout);
    final stderr = _collect(process.stderr);
    process.writeString(request.toJson());
    await process.closeStdin();
    final exit = await process.exit;
    final answer = await stdout;
    final complaint = await stderr;
    await process.close();

    if (exit != const ProcessExited(0)) {
      return EditProgramFailed(exit: exit, stderr: complaint.trim());
    }
    try {
      return EditAnswered(EditReplyMapper.fromJson(answer));
    } on Object {
      return EditProgramGarbled(answer);
    }
  }

  static Future<String> _collect(Stream<List<int>> bytes) =>
      utf8.decoder.bind(bytes).join();
}
