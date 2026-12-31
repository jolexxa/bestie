import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart';

/// Assets that every platform needs.
const sharedAppAssets = SharedAppAssets(
  caCert: AppAsset(
    path: 'cacert.pem',
    packageOwner: 'packages/ffi/curl_impersonate_dart',
    isPlatformSpecific: false,
    missingMessage:
        'CA certificate bundle (cacert.pem) not found. Run '
        '`dart tool/download_cert_assets.dart` from the repo root.',
  ),
  credits: AppAsset(
    path: 'CREDITS.md',
    bundleSubdir: '',
    missingMessage: 'Credits file (CREDITS.md) not found.',
  ),
  // Platform-specific -- the correct version of the shell will be resolved
  // based on the host platform.
  shellBin: AppAsset(
    path: 'shell/bin',
    packageOwner: 'packages/infra/agent_shell',
    missingMessage:
        'Shell userland (brush, coreutils, ripgrep, findutils, sed) not '
        'built. Run `dart tool/build_sidecar.dart --all` from the repo root.',
  ),
);

const posixSpawner = AppAsset(
  path: 'spawner',
  packageOwner: 'packages/ffi/posix_spawner',
  bundleUnit: AssetBundleUnit.ownerNativeDir,
  missingMessage:
      'Spawner helper (`spawner`) not found. Run '
      '`dart tool/build_spawner.dart` from the repo root.',
);

/// The program behind the edit tool, built like the spawner is.
const posixEditor = AppAsset(
  path: 'bestie_edit',
  packageOwner: 'packages/infra/bestie_edit',
  bundleUnit: AssetBundleUnit.ownerNativeDir,
  missingMessage:
      'Editor (`bestie_edit`) not found. Run '
      '`dart tool/build_sidecar.dart edit` from the repo root.',
);

/// The local inference server, built from `packages/bestie_server`.
const posixServer = AppAsset(
  path: 'bestie_server',
  packageOwner: 'packages/bestie_server',
  bundleSubdir: 'bin',
  bundleUnit: AssetBundleUnit.ownerCliBundle,
  sourceScript: _serverScript,
  missingMessage: 'Local inference server (`bestie_server`) not found.',
);

const _serverScript = 'packages/bestie_server/bin/bestie_server.dart';

const _sounds = AppAsset(
  path: 'sounds',
  packageOwner: '.',
  isPlatformSpecific: false,
  bundleSubdir: 'share',
  missingMessage: 'Restore the bundled sounds directory from assets/sounds/.',
);

const _speechPack = AppAsset(
  path: 'speech',
  packageOwner: '.',
  isPlatformSpecific: false,
  bundleSubdir: 'share',
  missingMessage: 'Speech pack manifest and notices missing.',
);
const _missingAudio =
    'Run `dart tool/build_speech_assets.dart` to enable audio.';

/// The native assets bestie resolves and ships on macOS.
const macOSAppAssets = PosixAppAssets(
  audio: AudioAssets(
    sounds: _sounds,
    miniaudio: AppAsset(
      path: 'libbestie_miniaudio.dylib',
      packageOwner: 'packages/ffi/miniaudio_dart',
      missingMessage: _missingAudio,
    ),
  ),
  speech: SpeechAssets(
    pack: _speechPack,
    webrtc: AppAsset(
      path: 'libbestie_webrtc_apm.dylib',
      packageOwner: 'packages/ffi/webrtc_audio_processing_dart',
      missingMessage: _missingAudio,
    ),
    ptts: AppAsset(
      path: 'libptts_adapter.dylib',
      packageOwner: 'packages/ffi/ptts_dart',
      missingMessage: _missingAudio,
    ),
    nemo: AppAsset(
      path: 'libnemo_speech_adapter.dylib',
      packageOwner: 'packages/ffi/nemo_speech_dart',
      missingMessage: _missingAudio,
      bundleSubdir: 'lib/speech/nemo',
      bundleUnit: AssetBundleUnit.ownerNativeDir,
    ),
  ),
  curl: AppAsset(
    path: 'libcurl-impersonate.dylib',
    packageOwner: 'packages/ffi/curl_impersonate_dart',
    bundleUnit: AssetBundleUnit.ownerNativeDir,
    missingMessage: 'Curl library (libcurl-impersonate.dylib) not found.',
  ),
  spawner: posixSpawner,
  editor: posixEditor,
  server: posixServer,
  shared: sharedAppAssets,
);

/// The native assets bestie resolves and ships on Linux.
const linuxAppAssets = PosixAppAssets(
  audio: AudioAssets(
    sounds: _sounds,
    miniaudio: AppAsset(
      path: 'libbestie_miniaudio.so',
      packageOwner: 'packages/ffi/miniaudio_dart',
      missingMessage: _missingAudio,
    ),
  ),
  speech: SpeechAssets(
    pack: _speechPack,
    webrtc: AppAsset(
      path: 'libbestie_webrtc_apm.so',
      packageOwner: 'packages/ffi/webrtc_audio_processing_dart',
      missingMessage: _missingAudio,
    ),
    ptts: AppAsset(
      path: 'libptts_adapter.so',
      packageOwner: 'packages/ffi/ptts_dart',
      missingMessage: _missingAudio,
    ),
    nemo: AppAsset(
      path: 'libnemo_speech_adapter.so',
      packageOwner: 'packages/ffi/nemo_speech_dart',
      missingMessage: _missingAudio,
      bundleSubdir: 'lib/speech/nemo',
      bundleUnit: AssetBundleUnit.ownerNativeDir,
    ),
  ),
  curl: AppAsset(
    path: 'libcurl-impersonate.so',
    packageOwner: 'packages/ffi/curl_impersonate_dart',
    bundleUnit: AssetBundleUnit.ownerNativeDir,
    missingMessage: 'Curl library (libcurl-impersonate.so) not found.',
  ),
  spawner: posixSpawner,
  editor: posixEditor,
  server: posixServer,
  shared: sharedAppAssets,
);

/// The native assets bestie resolves and ships on Windows.
const windowsAppAssets = WindowsAppAssets(
  audio: AudioAssets(
    sounds: _sounds,
    miniaudio: AppAsset(
      path: 'bestie_miniaudio.dll',
      packageOwner: 'packages/ffi/miniaudio_dart',
      missingMessage: _missingAudio,
    ),
  ),
  speech: SpeechAssets(
    pack: _speechPack,
    webrtc: AppAsset(
      path: 'bestie_webrtc_apm.dll',
      packageOwner: 'packages/ffi/webrtc_audio_processing_dart',
      missingMessage: _missingAudio,
    ),
    ptts: AppAsset(
      path: 'ptts_adapter.dll',
      packageOwner: 'packages/ffi/ptts_dart',
      missingMessage: _missingAudio,
    ),
    nemo: AppAsset(
      path: 'nemo_speech_adapter.dll',
      packageOwner: 'packages/ffi/nemo_speech_dart',
      missingMessage: _missingAudio,
      bundleSubdir: 'lib/speech/nemo',
      bundleUnit: AssetBundleUnit.ownerNativeDir,
    ),
  ),
  curl: AppAsset(
    path: 'libcurl-impersonate.dll',
    packageOwner: 'packages/ffi/curl_impersonate_dart',
    bundleUnit: AssetBundleUnit.ownerNativeDir,
    missingMessage: 'Curl library (libcurl-impersonate.dll) not found.',
  ),
  conptyLibrary: AppAsset(
    path: 'conpty.dll',
    packageOwner: 'packages/ffi/win32_dart',
    bundleUnit: AssetBundleUnit.ownerNativeDir,
    missingMessage:
        'Console host library (conpty.dll) not found. Run '
        '`dart tool/download_openconsole_assets.dart` from the repo root.',
  ),
  consoleHostExecutable: AppAsset(
    path: 'OpenConsole.exe',
    packageOwner: 'packages/ffi/win32_dart',
    bundleUnit: AssetBundleUnit.ownerNativeDir,
    missingMessage:
        'Console host (OpenConsole.exe) not found. Run '
        '`dart tool/download_openconsole_assets.dart` from the repo root.',
  ),
  editor: AppAsset(
    path: 'bestie_edit.exe',
    packageOwner: 'packages/infra/bestie_edit',
    bundleUnit: AssetBundleUnit.ownerNativeDir,
    missingMessage:
        'Editor (`bestie_edit.exe`) not found. Run '
        '`dart tool/build_sidecar.dart edit` from the repo root.',
  ),
  server: AppAsset(
    path: 'bestie_server.exe',
    packageOwner: 'packages/bestie_server',
    bundleSubdir: 'bin',
    bundleUnit: AssetBundleUnit.ownerCliBundle,
    sourceScript: _serverScript,
    missingMessage: 'Local inference server (`bestie_server.exe`) not found.',
  ),
  shared: sharedAppAssets,
);
