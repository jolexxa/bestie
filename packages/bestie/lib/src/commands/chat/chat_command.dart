import 'package:args/command_runner.dart';
import 'package:bestie/src/commands/command_host.dart';
import 'package:intentions/intentions.dart';
import 'package:io/io.dart';

@view
final class ChatCommand extends Command<int> {
  ChatCommand(this._host);
  final CommandHost _host;

  @override
  String get name => 'chat';

  @override
  String get description => 'Open interactive terminal chat.';

  @override
  bool get takesArguments => false;

  @override
  Future<int> run() async {
    await _host.chat();
    return ExitCode.success.code;
  }
}
