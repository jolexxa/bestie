import 'dart:async';

import 'package:args/args.dart';
import 'package:args/command_runner.dart';
import 'package:intentions/intentions.dart';
import 'package:io/io.dart';

/// Keeps diagnostics off the command's output stream.
@view
abstract class HeadlessCommand extends Command<int> {
  HeadlessCommand(this.errors);
  final StringSink errors;

  @override
  bool get takesArguments => false;

  String get operation;

  @override
  Future<int> run() async {
    final options = argResults!;
    // A repeated permission or model option must never silently win.
    final supplied = options.arguments.where((arg) => arg.startsWith('--'));
    if (supplied.length != options.options.where(options.wasParsed).length) {
      usageException('Specify each option only once.');
    }
    try {
      return await runZoned(
        () => execute(options),
        zoneSpecification: ZoneSpecification(
          print: (_, _, _, line) => errors.writeln(line),
        ),
      );
    } on UsageException {
      rethrow;
    } on Object catch (error) {
      return failure(error);
    }
  }

  Future<int> execute(ArgResults options);

  int failure(Object reason) {
    errors.writeln('$operation failed: $reason');
    return ExitCode.software.code;
  }
}
