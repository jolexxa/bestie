import 'package:args/args.dart';
import 'package:args/command_runner.dart';
import 'package:bestie/src/commands/command_host.dart';
import 'package:intentions/intentions.dart';
import 'package:sandbox_windows/sandbox_windows.dart';

@view
final class SandboxGrantCommand extends Command<int> {
  SandboxGrantCommand(this._host);
  final CommandHost _host;

  @override
  String get name => grantSandboxAncestorsFlag;

  @override
  String get description => 'Verify and apply Windows sandbox grants.';

  @override
  bool get hidden => true;

  @override
  final ArgParser argParser = ArgParser.allowAnything();

  @override
  int run() => _host.grantAncestors(argResults!.arguments);
}
