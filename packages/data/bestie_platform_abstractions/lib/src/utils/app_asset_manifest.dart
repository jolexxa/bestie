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

/// The native assets a POSIX platform (macOS, Linux) resolves at runtime and
/// ships in its release bundle. macOS and Linux share this shape; only the
/// concrete library filenames differ.
@model
final class PosixAppAssets {
  const PosixAppAssets({
    required this.curl,
    required this.spawner,
    required this.editor,
    required this.server,
    required this.shared,
    required this.speech,
  });

  final AppAsset curl;

  /// The PTY helper binary.
  final AppAsset spawner;

  /// The `bestie_edit` program behind the edit tool.
  final AppAsset editor;

  /// The local inference server.
  final AppAsset server;

  final SharedAppAssets shared;
  final SpeechAssets speech;

  /// Every asset this platform ships — the single source of truth for both
  /// runtime resolution and release bundling.
  List<AppAsset> get bundleAssets => [
    curl,
    spawner,
    editor,
    server,
    ...shared.all,
    ...speech.all,
  ];
}

/// The native assets Windows resolves at runtime and ships in its release
/// bundle.
@model
final class WindowsAppAssets {
  const WindowsAppAssets({
    required this.curl,
    required this.conptyLibrary,
    required this.consoleHostExecutable,
    required this.editor,
    required this.server,
    required this.shared,
    required this.speech,
  });

  final AppAsset curl;

  /// Microsoft's redistributable ConPTY.
  final AppAsset conptyLibrary;

  /// The console host `conpty.dll` launches.
  final AppAsset consoleHostExecutable;

  /// The `bestie_edit` program behind the edit tool.
  final AppAsset editor;

  /// The local inference server.
  final AppAsset server;

  final SharedAppAssets shared;
  final SpeechAssets speech;

  /// Every asset this platform ships — the single source of truth for both
  /// runtime resolution and release bundling.
  List<AppAsset> get bundleAssets => [
    curl,
    conptyLibrary,
    consoleHostExecutable,
    editor,
    server,
    ...shared.all,
    ...speech.all,
  ];
}

/// Audio is optional at startup. Resolve paths without loading any libraries.
@model
final class SpeechAssets {
  const SpeechAssets({
    required this.miniaudio,
    required this.webrtc,
    required this.nemo,
    required this.ptts,
    required this.pack,
  });

  final AppAsset miniaudio;
  final AppAsset webrtc;
  final AppAsset nemo;
  final AppAsset ptts;
  final AppAsset pack;

  List<AppAsset> get all => [miniaudio, webrtc, nemo, ptts, pack];

  SpeechPaths resolve(AppAssetResolver resolver) => SpeechPaths(
    miniaudio: resolver.pathFor(miniaudio),
    webrtc: resolver.pathFor(webrtc),
    nemo: resolver.pathFor(nemo),
    ptts: resolver.pathFor(ptts),
    pack: resolver.pathFor(pack),
  );
}

@model
final class SpeechPaths {
  const SpeechPaths({
    required this.miniaudio,
    required this.webrtc,
    required this.nemo,
    required this.ptts,
    required this.pack,
  });
  final String miniaudio;
  final String webrtc;
  final String nemo;
  final String ptts;
  final String pack;
}
