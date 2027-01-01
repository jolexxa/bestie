import 'package:bestie/src/app/app_context.dart';
import 'package:bestie/src/app/platform_composition.dart';
import 'package:bestie/src/commands/acp/acp_host.dart';
import 'package:bestie/src/commands/chat/terminal_host.dart';
import 'package:bestie/src/commands/voice/voice_self_test.dart';
import 'package:built_in_server_repository/built_in_server_repository.dart';
import 'package:built_in_server_use_case/built_in_server_use_case.dart';
import 'package:file/file.dart';
import 'package:intentions/intentions.dart';
import 'package:platform/platform.dart';
import 'package:sandbox_windows/sandbox_windows.dart';
import 'package:voice_self_test_use_case/voice_self_test_use_case.dart';

/// Creates the resources needed by the selected command after validation.
@viewModel
class CommandHost {
  CommandHost({
    required this.platform,
    required this.fileSystem,
    required this.bundled,
  });

  final Platform platform;
  final FileSystem fileSystem;
  final bool bundled;

  Future<void> chat() => runChat(
    fileSystem: fileSystem,
    hostPlatform: platform,
    bundled: bundled,
  );

  int grantAncestors(List<String> arguments) => SandboxAncestorGrant(
    capabilitySid: SandboxAncestorGrant.derivedCapabilitySid(),
  ).runVerified(arguments);

  Future<void> acp({
    required String? model,
    required bool allowUnsandboxedRequests,
  }) => _headless((app) async {
    await app.start();
    await serveAcp(
      app,
      model,
      allowUnsandboxedRequests: allowUnsandboxedRequests,
    );
  });

  Future<GpuRecovery> recoverGpu(String? confirmation) => _headless(
    (app) => BuiltInServerUseCase.recoverGpu(
      app.builtInServerRepository,
      confirmation,
    ),
  );

  Future<VoiceSelfTestResult> verifyVoice(VoiceTestMode mode) => _headless(
    (app) => VoiceSelfTestHost(
      VoiceSelfTestUseCase(downloads: app.downloads, speech: app.speech),
    ).run(app, mode),
  );

  Future<T> _headless<T>(Future<T> Function(AppContext) run) async {
    final app = await openHeadlessApp(
      hostPlatform: platform,
      fileSystem: fileSystem,
      bundled: bundled,
    );
    final T result;
    final bool released;
    try {
      result = await run(app);
    } finally {
      released =
          await app.dispose(leaveSharedModelRunning: true) == AppClose.closed ||
          await app.dispose(leaveSharedModelRunning: true) == AppClose.closed;
    }
    if (!released) {
      throw StateError('Provider or session release is still pending.');
    }
    return result;
  }
}
