/// Which prompt format runs a model, from its architecture and chat
/// template. Template signatures follow llama.cpp's
/// `llm_chat_detect_template` (MIT, the ggml authors).
library;

import 'package:intentions/intentions.dart';
import 'package:local_models_repository/src/models/unsupported_reason.dart';
import 'package:local_models_repository/src/support/reasoning.dart';
import 'package:local_server_protocol/local_server_protocol.dart'
    show ModelReasoning;
import 'package:model_profiles/model_profiles.dart';

@model
enum ArchitectureFamily {
  qwen2,
  qwen3,
  qwen35,
  qwen4exp,
  gptOss,
  gemma4,
  glm4,
  museGlimmer,
}

@model
sealed class ModelArchitecture {
  const ModelArchitecture(this.identifier);

  factory ModelArchitecture.parse(String raw) {
    final family = switch (_canonical(raw)) {
      'qwen2' => ArchitectureFamily.qwen2,
      'qwen3' || 'qwen3moe' || 'qwen3next' => ArchitectureFamily.qwen3,
      'qwen35' || 'qwen35moe' => ArchitectureFamily.qwen35,
      'qwen4exp' => ArchitectureFamily.qwen4exp,
      'museglimmer' => ArchitectureFamily.museGlimmer,
      'gptoss' => ArchitectureFamily.gptOss,
      'gemma4' => ArchitectureFamily.gemma4,
      'glm4' || 'glm4moe' => ArchitectureFamily.glm4,
      _ => null,
    };
    return family == null
        ? AnyArchitecture(raw)
        : KnownArchitecture(raw, family);
  }
  final String identifier;
}

@model
final class KnownArchitecture extends ModelArchitecture {
  const KnownArchitecture(super.identifier, this.family);
  final ArchitectureFamily family;
}

@model
final class AnyArchitecture extends ModelArchitecture {
  const AnyArchitecture(super.identifier);
}

@model
sealed class ProfileMatch {
  const ProfileMatch();

  ProfileMatch selecting(ModelProfileId? preference) => switch (this) {
    ProfileUnmatched() when preference != null => SelectedProfile(preference),
    _ => this,
  };
}

@model
sealed class ProfileMatched extends ProfileMatch {
  const ProfileMatched(this.profile, this.reasoning);
  final ModelReasoning reasoning;

  final ModelProfileId profile;
}

@model
final class DetectedProfile extends ProfileMatched {
  const DetectedProfile(super.profile, super.reasoning);
}

@model
final class SelectedProfile extends ProfileMatched {
  SelectedProfile(ModelProfileId id) : super(id, detectReasoning(id, null));
}

@model
final class ProfileUnmatched extends ProfileMatch {
  const ProfileUnmatched(this.reason);

  final ProfileUnavailable reason;
}

/// The prompt format for [architecture], provided [chatTemplate] is written
/// in it. A fine-tune that swapped in another family's template, such as
/// DeepSeek's R1 distills of Qwen, matches nothing.
///
/// GLM-5 (`glm-dsa`) and Phi-4 (`phi3`) fall through on purpose: their
/// templates resemble GLM-4 and ChatML but neither format runs them.
ProfileMatch profileFor(String architecture, String? chatTemplate) {
  final template = chatTemplate ?? '';
  final profile = switch (ModelArchitecture.parse(architecture)) {
    AnyArchitecture() => null,
    KnownArchitecture(:final family) => switch (family) {
      ArchitectureFamily.qwen2 => ModelProfileId.qwen25,
      ArchitectureFamily.qwen3 => _qwen3Profile(template),
      ArchitectureFamily.qwen35 => ModelProfileId.qwen35,
      ArchitectureFamily.qwen4exp => ModelProfileId.qwen4exp,
      ArchitectureFamily.museGlimmer => ModelProfileId.museGlimmer,
      ArchitectureFamily.gptOss => ModelProfileId.gptOss,
      ArchitectureFamily.gemma4 => ModelProfileId.gemma4,
      ArchitectureFamily.glm4 => ModelProfileId.glm4,
    },
  };
  return switch (profile) {
    final profile? when _speaks(profile, template) => DetectedProfile(
      profile,
      detectReasoning(profile, template),
    ),
    _? => ProfileUnmatched(TemplateUnrecognized(architecture)),
    null => ProfileUnmatched(ArchitectureUnsupported(architecture)),
  };
}

/// Lowercase with separators stripped, so `gpt-oss` and `gpt_oss` agree.
String _canonical(String architecture) =>
    architecture.toLowerCase().replaceAll(RegExp('[-_]'), '');

/// Thinking takes priority over XML tools: some coder fine-tunes carry both,
/// and they think.
ModelProfileId _qwen3Profile(String template) => switch (template) {
  _ when _isQwen35(template) => ModelProfileId.qwen35,
  _ when template.contains('enable_thinking') => ModelProfileId.qwen3,
  _ when template.contains('<function=') || template.contains('<parameter') =>
    ModelProfileId.qwen3Coder,
  _ => ModelProfileId.qwen3,
};

bool _isQwen35(String template) =>
    template.contains('enable_thinking') &&
    template.contains('<function=') &&
    template.contains('<|vision_start|>');

/// Whether [template] carries the turn markers of [profile]'s format.
bool _speaks(ModelProfileId profile, String template) => switch (profile) {
  ModelProfileId.qwen25 ||
  ModelProfileId.qwen3 ||
  ModelProfileId.qwen3Coder ||
  ModelProfileId.qwen35 ||
  ModelProfileId.qwen4exp =>
    template.contains('<|im_start|>') && !template.contains('<|im_sep|>'),
  ModelProfileId.museGlimmer =>
    template.contains('<|start|>assistant to=') &&
        template.contains('<|message|>') &&
        template.contains('<|eom|>') &&
        template.contains('<|eot|>'),
  ModelProfileId.gptOss =>
    template.contains('<|start|>') && template.contains('<|channel|>'),
  ModelProfileId.gemma4 =>
    template.contains('<|turn>') && template.contains('<turn|>'),
  ModelProfileId.glm4 => template.contains('[gMASK]<sop>'),
};
