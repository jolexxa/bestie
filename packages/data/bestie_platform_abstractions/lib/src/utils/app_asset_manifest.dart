import 'package:bestie_platform_abstractions/src/utils/app_asset.dart';
import 'package:intentions/intentions.dart';

/// Assets that ship on every platform.
@model
final class SharedAppAssets {
  const SharedAppAssets({
    required this.caCert,
    required this.credits,
    required this.shellBin,
  });

  /// The CA certificate bundle curl-impersonate verifies TLS peers against.
  final AppAsset caCert;

  /// The `CREDITS.md` attribution document shown on the config overlay's
  /// Credits page.
  final AppAsset credits;

  /// The confined shell userland's `bin/` (brush + the coreutils multicall).
  final AppAsset shellBin;

  /// Every shared asset, for composing each platform's bundle manifest.
  List<AppAsset> get all => [caCert, credits, shellBin];
}

/// The assets resolved at runtime and shipped in the release bundle.
@model
sealed class PlatformAppAssets {
  const PlatformAppAssets({
    required this.curl,
    required this.editor,
    required this.server,
    required this.shared,
    required this.audio,
    required this.speech,
  });

  final AppAsset curl;

  /// The `bestie_edit` program behind the edit tool.
  final AppAsset editor;

  /// The local inference server.
  final AppAsset server;

  final SharedAppAssets shared;
  final AudioAssets audio;
  final SpeechAssets speech;

  List<AppAsset> get _terminalAssets;

  List<AppAsset> get bundleAssets => [
    curl,
    ..._terminalAssets,
    editor,
    server,
    ...shared.all,
    ...audio.all,
    ...speech.all,
  ];
}

@model
final class PosixAppAssets extends PlatformAppAssets {
  const PosixAppAssets({
    required super.curl,
    required this.spawner,
    required super.editor,
    required super.server,
    required super.shared,
    required super.audio,
    required super.speech,
  });

  /// The PTY helper binary.
  final AppAsset spawner;

  @override
  List<AppAsset> get _terminalAssets => [spawner];
}

@model
final class WindowsAppAssets extends PlatformAppAssets {
  const WindowsAppAssets({
    required super.curl,
    required this.conptyLibrary,
    required this.consoleHostExecutable,
    required super.editor,
    required super.server,
    required super.shared,
    required super.audio,
    required super.speech,
  });

  /// Microsoft's redistributable ConPTY.
  final AppAsset conptyLibrary;

  /// The console host `conpty.dll` launches.
  final AppAsset consoleHostExecutable;

  @override
  List<AppAsset> get _terminalAssets => [conptyLibrary, consoleHostExecutable];
}

/// Shared device library and bundled clips, available independently of speech.
@model
final class AudioAssets {
  const AudioAssets({required this.miniaudio, required this.sounds});

  final AppAsset miniaudio;
  final AppAsset sounds;

  List<AppAsset> get all => [miniaudio, sounds];

  AudioPaths resolve(AppAssetResolver resolver) => AudioPaths(
    miniaudio: resolver.pathFor(miniaudio),
    sounds: resolver.pathFor(sounds),
  );
}

@model
final class AudioPaths {
  const AudioPaths({required this.miniaudio, required this.sounds});

  final String miniaudio;
  final String sounds;
}

/// Speech is optional at startup. Resolve paths without loading any libraries.
@model
final class SpeechAssets {
  const SpeechAssets({
    required this.webrtc,
    required this.nemo,
    required this.ptts,
    required this.pack,
  });

  final AppAsset webrtc;
  final AppAsset nemo;
  final AppAsset ptts;
  final AppAsset pack;

  List<AppAsset> get all => [webrtc, nemo, ptts, pack];

  SpeechPaths resolve(AppAssetResolver resolver) => SpeechPaths(
    webrtc: resolver.pathFor(webrtc),
    nemo: resolver.pathFor(nemo),
    ptts: resolver.pathFor(ptts),
    pack: resolver.pathFor(pack),
  );
}

@model
final class SpeechPaths {
  const SpeechPaths({
    required this.webrtc,
    required this.nemo,
    required this.ptts,
    required this.pack,
  });
  final String webrtc;
  final String nemo;
  final String ptts;
  final String pack;
}
