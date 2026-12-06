import 'package:command_protocol/command_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:meta/meta.dart';

/// Opens the provider's model picker on one provider for this launch only.
@immutable
@model
final class ModelPickerLaunchContext extends CommandLaunchContext {
  const ModelPickerLaunchContext(this.providerId);

  static const commandId = 'provider.select_model';

  final String providerId;
}
