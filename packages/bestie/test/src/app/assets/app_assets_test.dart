import 'package:bestie/src/app/assets/app_assets.dart';
import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart';
import 'package:test/test.dart';

void main() {
  test('shared assets ship on every platform manifest', () {
    for (final assets in [macOSAppAssets, linuxAppAssets]) {
      expect(assets.bundleAssets, containsAll(sharedAppAssets.all));
    }
    expect(windowsAppAssets.bundleAssets, containsAll(sharedAppAssets.all));
  });

  test('every platform ships the local inference server in bin/', () {
    for (final server in [
      macOSAppAssets.server,
      linuxAppAssets.server,
      windowsAppAssets.server,
    ]) {
      expect(server.bundleSubdir, 'bin');
      expect(server.bundleUnit, AssetBundleUnit.ownerCliBundle);
    }
    for (final assets in [macOSAppAssets, linuxAppAssets]) {
      expect(assets.bundleAssets, contains(assets.server));
    }
    expect(
      windowsAppAssets.bundleAssets,
      contains(windowsAppAssets.server),
    );
    expect(windowsAppAssets.server.path, 'bestie_server.exe');
  });

  test('each platform ships ptts in lib/ and isolates the NeMo SDK', () {
    for (final bundle in [
      macOSAppAssets.bundleAssets,
      linuxAppAssets.bundleAssets,
      windowsAppAssets.bundleAssets,
    ]) {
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
    expect(macOSAppAssets.speech.ptts.path, 'libptts_adapter.dylib');
    expect(macOSAppAssets.spawner.path, 'spawner');
  });

  test('Linux ships the elf native libraries', () {
    expect(linuxAppAssets.curl.path, 'libcurl-impersonate.so');
    expect(linuxAppAssets.speech.ptts.path, 'libptts_adapter.so');
    expect(linuxAppAssets.spawner.path, 'spawner');
  });

  test('Windows ships the dll native libraries and console host', () {
    expect(windowsAppAssets.curl.path, 'libcurl-impersonate.dll');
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
