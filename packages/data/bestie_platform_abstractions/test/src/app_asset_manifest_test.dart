import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _Resolver extends Mock implements AppAssetResolver {}

const _caCert = AppAsset(path: 'cacert.pem', missingMessage: 'no cert');
const _credits = AppAsset(path: 'CREDITS.md', missingMessage: 'no credits');
const _shellBin = AppAsset(path: 'shell/bin', missingMessage: 'no shell');

const _server = AppAsset(path: 'bestie_server', missingMessage: 'no server');

const _shared = SharedAppAssets(
  caCert: _caCert,
  credits: _credits,
  shellBin: _shellBin,
);

const _audio = AudioAssets(
  miniaudio: AppAsset(path: 'audio', missingMessage: 'no audio'),
  sounds: AppAsset(path: 'sounds', missingMessage: 'no sounds'),
);

const _speech = SpeechAssets(
  webrtc: AppAsset(path: 'echo', missingMessage: 'no echo'),
  nemo: AppAsset(path: 'recognition', missingMessage: 'no recognizer'),
  ptts: AppAsset(path: 'synthesis', missingMessage: 'no synthesizer'),
  pack: AppAsset(path: 'speech', missingMessage: 'no pack'),
);

void main() {
  test('resolves the mixer and sounds independently of speech', () {
    final resolver = _Resolver();
    when(() => resolver.pathFor(_audio.miniaudio)).thenReturn('/lib/mixer');
    when(() => resolver.pathFor(_audio.sounds)).thenReturn('/share/sounds');
    final paths = _audio.resolve(resolver);
    expect(paths.miniaudio, '/lib/mixer');
    expect(paths.sounds, '/share/sounds');
  });

  test('resolves independent speech assets without requiring installation', () {
    final resolver = _Resolver();
    for (final asset in _speech.all) {
      when(() => resolver.pathFor(asset)).thenReturn('/bundle/${asset.path}');
    }
    final paths = _speech.resolve(resolver);
    expect(paths.webrtc, '/bundle/echo');
    expect(paths.nemo, '/bundle/recognition');
    expect(paths.ptts, '/bundle/synthesis');
    expect(paths.pack, '/bundle/speech');
  });

  test('SharedAppAssets.all lists every shared asset', () {
    expect(_shared.all, [_caCert, _credits, _shellBin]);
  });

  test('PosixAppAssets.bundleAssets composes natives with shared assets', () {
    const curl = AppAsset(path: 'libcurl', missingMessage: 'no curl');
    const spawner = AppAsset(path: 'spawner', missingMessage: 'no spawner');
    const editor = AppAsset(path: 'bestie_edit', missingMessage: 'no editor');

    const assets = PosixAppAssets(
      audio: _audio,
      speech: _speech,
      curl: curl,
      spawner: spawner,
      editor: editor,
      server: _server,
      shared: _shared,
    );

    expect(assets.bundleAssets, [
      curl,
      spawner,
      editor,
      _server,
      ..._shared.all,
      ..._audio.all,
      ..._speech.all,
    ]);
    expect(assets.server, _server);
  });

  test('WindowsAppAssets.bundleAssets composes natives with shared assets', () {
    const curl = AppAsset(path: 'curl.dll', missingMessage: 'no curl');
    const conpty = AppAsset(path: 'conpty.dll', missingMessage: 'no conpty');
    const console = AppAsset(
      path: 'OpenConsole.exe',
      missingMessage: 'no host',
    );

    const editor = AppAsset(
      path: 'bestie_edit.exe',
      missingMessage: 'no editor',
    );

    const assets = WindowsAppAssets(
      audio: _audio,
      speech: _speech,
      curl: curl,
      conptyLibrary: conpty,
      consoleHostExecutable: console,
      editor: editor,
      server: _server,
      shared: _shared,
    );

    expect(assets.server, _server);
    expect(assets.bundleAssets, [
      curl,
      conpty,
      console,
      editor,
      _server,
      ..._shared.all,
      ..._audio.all,
      ..._speech.all,
    ]);
  });
}
