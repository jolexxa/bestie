import 'package:test/test.dart';

import 'gpt_oss.dart';
import 'provider.dart';

final class BuiltInServer implements TestProvider {
  @override
  String get tag => 'local';

  @override
  String get displayName => 'Built-in server';

  @override
  Future<Map<String, Object>> start() async {
    final job = modelJob;
    if (!await verified(job)) {
      fail(
        'Missing or invalid GPT-OSS 20B at ${job.targetPathFor(gptOss)}. '
        'Run dart run melos exec --scope=bestie_e2e -- '
        'dart run tool/setup_model.dart',
      );
    }
    return {
      'provider': {
        'model': 'local:openai_gpt-oss-20b-mxfp4-088e0908',
        'local': {'contextCap': 8192},
      },
      'models': {
        'paths': [job.directory],
      },
    };
  }
}
