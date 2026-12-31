import 'package:args/args.dart';
import 'package:bestie/src/commands/command_host.dart';
import 'package:bestie/src/commands/headless_command.dart';
import 'package:intentions/intentions.dart';
import 'package:io/io.dart';
import 'package:provider_protocol/provider_protocol.dart';

@view
final class AcpCommand extends HeadlessCommand {
  AcpCommand(this._host, super.errors) {
    argParser
      ..addOption(
        'model',
        valueHelp: 'provider:model',
        help: 'Override the configured model.',
      )
      ..addFlag(
        _allow,
        negatable: false,
        help: 'Allow requests to run outside the sandbox.',
      );
  }

  static const _allow = 'allow-unsandboxed-requests';
  final CommandHost _host;

  @override
  String get name => 'acp';

  @override
  String get operation => 'ACP';

  @override
  String get description =>
      'Serve the Agent Client Protocol over standard input and output.';

  @override
  Future<int> execute(ArgResults options) async {
    final model = options.option('model');
    if (model != null &&
        (model.trim() != model ||
            model.startsWith('-') ||
            ProviderModelRef.parse(model) == null)) {
      usageException('Expected --model provider:model.');
    }
    await _host.acp(
      model: model,
      allowUnsandboxedRequests: options.flag(_allow),
    );
    return ExitCode.success.code;
  }
}
