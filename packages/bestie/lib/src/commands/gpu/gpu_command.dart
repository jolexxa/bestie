import 'package:args/args.dart';
import 'package:args/command_runner.dart';
import 'package:bestie/src/commands/command_host.dart';
import 'package:bestie/src/commands/headless_command.dart';
import 'package:built_in_server_repository/built_in_server_repository.dart';
import 'package:intentions/intentions.dart';
import 'package:io/io.dart';

@view
final class GpuCommand extends Command<int> {
  GpuCommand(CommandHost host, StringSink output, StringSink errors) {
    addSubcommand(_Recover(host, output, errors));
  }

  @override
  String get name => 'gpu';

  @override
  String get description => 'Manage exclusive GPU access.';
}

@view
final class _Recover extends HeadlessCommand {
  _Recover(this._host, this._output, super.errors) {
    argParser.addOption(
      'confirm',
      valueHelp: 'reservation',
      help:
          'Release the displayed reservation after verifying the job stopped.',
    );
  }

  final CommandHost _host;
  final StringSink _output;

  @override
  String get name => 'recover';

  @override
  String get operation => 'GPU recovery';

  @override
  String get description => 'Inspect or release an abandoned GPU reservation.';

  @override
  Future<int> execute(ArgResults options) async {
    switch (await _host.recoverGpu(options.option('confirm'))) {
      case GpuVerificationNeeded(:final hold):
        _output
          ..writeln(
            'Abandoned GPU reservation: '
            '${hold.identity?.toJson() ?? hold.token}',
          )
          ..writeln('Verify that the job and all its processes have stopped.')
          ..writeln('Only then run bestie gpu recover --confirm ${hold.token}');
      case GpuRecoveryComplete(:final message):
        _output.writeln(message);
      case GpuRecoveryFailed(:final message):
        return failure(message);
    }
    return ExitCode.success.code;
  }
}
