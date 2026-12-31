import 'package:bestie/src/app/assets/app_assets.dart';
import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart';
import 'package:file/memory.dart';
import 'package:test/test.dart';

void main() {
  const platforms = [macOSAppAssets, linuxAppAssets, windowsAppAssets];

  test('shared assets ship on every platform manifest', () {
    for (final assets in platforms) {
      expect(assets.bundleAssets, containsAll(sharedAppAssets.all));
    }
  });

  test('the mixer and sound directory ship once per platform', () {
    for (final assets in platforms) {
      final audio = assets.audio;
      expect(
        assets.bundleAssets.where(
          (asset) => asset.packageOwner == 'packages/ffi/miniaudio_dart',
        ),
        [audio.miniaudio],
      );
      expect(audio.miniaudio.bundleSubdir, 'lib');
      expect(
        assets.bundleAssets.where((asset) => asset.path == 'sounds'),
        [audio.sounds],
      );
      expect(audio.sounds.bundleUnit, AssetBundleUnit.assetPath);
    }
  });

  test('sounds resolve before any clips or speech models are installed', () {
    final fs = MemoryFileSystem.test();
    AppAssetResolver resolver({required bool bundled}) => AppAssetResolver(
      bundled: bundled,
      fileSystem: fs,
      executableDir: '/release/bin',
      repoRoot: '/repo',
      platformDir: 'linux',
      archDir: 'x64',
    );
    for (final assets in platforms) {
      final source = assets.audio.resolve(resolver(bundled: false));
      final release = assets.audio.resolve(resolver(bundled: true));
      expect(source.sounds, '/repo/assets/sounds');
      expect(release.sounds, '/release/share/sounds');
    }
  });

  test('every platform ships the local inference server in bin/', () {
    for (final assets in platforms) {
      expect(assets.server.bundleSubdir, 'bin');
      expect(assets.server.bundleUnit, AssetBundleUnit.ownerCliBundle);
      expect(assets.bundleAssets, contains(assets.server));
    }
    expect(windowsAppAssets.server.path, 'bestie_server.exe');
  });

  test('each platform ships ptts in lib/ and isolates the NeMo SDK', () {
    for (final assets in platforms) {
      final bundle = assets.bundleAssets;
      final synthesizer = bundle.singleWhere(
        (asset) => asset.packageOwner == 'packages/ffi/ptts_dart',
      );
      expect(synthesizer.bundleSubdir, 'lib');
      expect(synthesizer.bundleUnit, AssetBundleUnit.assetPath);
      final recognizer = bundle.singleWhere(
        (asset) => asset.packageOwner == 'packages/ffi/nemo_speech_dart',
      );
      expect(recognizer.bundleSubdir, 'lib/speech/nemo');
      expect(recognizer.bundleUnit, AssetBundleUnit.ownerNativeDir);
    }
  });

  test('macOS ships the mach-o native libraries', () {
    expect(macOSAppAssets.curl.path, 'libcurl-impersonate.dylib');
    expect(macOSAppAssets.audio.miniaudio.path, 'libbestie_miniaudio.dylib');
    expect(macOSAppAssets.speech.ptts.path, 'libptts_adapter.dylib');
    expect(macOSAppAssets.spawner.path, 'spawner');
  });

  test('Linux ships the elf native libraries', () {
    expect(linuxAppAssets.curl.path, 'libcurl-impersonate.so');
    expect(linuxAppAssets.audio.miniaudio.path, 'libbestie_miniaudio.so');
    expect(linuxAppAssets.speech.ptts.path, 'libptts_adapter.so');
    expect(linuxAppAssets.spawner.path, 'spawner');
  });

  test('Windows ships the dll native libraries and console host', () {
    expect(windowsAppAssets.curl.path, 'libcurl-impersonate.dll');
    expect(windowsAppAssets.audio.miniaudio.path, 'bestie_miniaudio.dll');
    expect(windowsAppAssets.speech.ptts.path, 'ptts_adapter.dll');
    expect(windowsAppAssets.conptyLibrary.path, 'conpty.dll');
    expect(windowsAppAssets.consoleHostExecutable.path, 'OpenConsole.exe');
  });

  test('Windows bundles no POSIX-only spawner helper', () {
    expect(
      windowsAppAssets.bundleAssets.map((a) => a.path),
      isNot(contains('spawner')),
    );
  });
}
