import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';

Future<void> main(List<String> args) => build(args, (input, output) async {
  if (!input.config.buildCodeAssets ||
      input.config.code.targetOS != OS.windows) {
    return;
  }
  output.assets.code.add(
    CodeAsset(
      package: input.packageName,
      name: 'src/bindings/firewall.dart',
      linkMode: DynamicLoadingSystem(Uri.file('FirewallAPI.dll')),
    ),
  );
});
