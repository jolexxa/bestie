import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:path/path.dart' as p;

Future<void> main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    final target = input.config.code;
    final os = target.targetOS;
    final arch = target.targetArchitecture;
    final String name;
    if (os == OS.macOS && arch == Architecture.arm64) {
      name = 'libbestie_webrtc_apm.dylib';
    } else if (os == OS.windows && arch == Architecture.x64) {
      name = 'bestie_webrtc_apm.dll';
    } else if (os == OS.linux && arch == Architecture.x64) {
      name = 'libbestie_webrtc_apm.so';
    } else {
      return;
    }

    var directory = Directory.fromUri(input.packageRoot);
    for (final part in ['assets', 'native', os.name, arch.name]) {
      output.dependencies.add(directory.uri);
      directory = Directory(p.join(directory.path, part));
      if (!directory.existsSync()) return;
    }
    output.dependencies.add(directory.uri);
    final source = File(p.join(directory.path, name));
    if (!source.existsSync()) return;
    output.dependencies.add(source.uri);
    final binary = await source.copy(
      input.outputDirectoryShared.resolve(name).toFilePath(),
    );
    output.assets.code.add(
      CodeAsset(
        package: input.packageName,
        name: name,
        linkMode: DynamicLoadingBundled(),
        file: binary.uri,
      ),
    );
  });
}
