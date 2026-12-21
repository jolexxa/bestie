import 'package:hugging_face_client/hugging_face_client.dart';
import 'package:intentions/intentions.dart';
import 'package:local_models_repository/src/local_models_repository.dart';
import 'package:local_models_repository/src/models/gguf_assembly.dart';
import 'package:local_models_repository/src/models/quant_type.dart';
import 'package:local_models_repository/src/models/repo_resolution.dart';
import 'package:local_models_repository/src/models/unsupported_reason.dart';
import 'package:local_models_repository/src/support/gguf_assembler.dart';
import 'package:local_models_repository/src/support/gguf_file_name.dart';
import 'package:local_models_repository/src/support/model_family.dart';
import 'package:local_models_repository/src/support/model_task.dart';
import 'package:path/path.dart' as p;

/// Reads a Hugging Face repo and lists every complete quant it offers for
/// download.
@PartOf(LocalModelsRepository)
class RepoResolver {
  const RepoResolver(this._hub);

  final HubClient _hub;

  Future<RepoResolution> resolve(String repo) async {
    final id = RepoId.tryParse(repo);
    if (id == null) return RepoNotFound(repo: repo);
    return switch (await _hub.getModel(id)) {
      HfRepoResolved(:final model) => _offer(
        RepoId.tryParse(model.id) ?? id,
        model,
      ),
      HfRepoNotFound() => RepoNotFound(repo: repo),
      HfRequestFailed(:final message, :final statusCode) => RepoLookupFailed(
        access: HubAccessIssue.fromStatus(statusCode),
        repo: repo,
        message: message,
      ),
    };
  }

  RepoResolution _offer(RepoId id, HfModel model) {
    final repo = id.fullName;
    final files = {
      for (final file in model.siblings ?? const <SiblingInfo>[])
        file.relativeFilename: file,
    };
    final names = files.keys
        .map((path) => GgufFileName(path, paths: p.url))
        .toList();
    final assembler = GgufAssembler(names);
    final projectors = [
      for (final name in names)
        if (name.isProjector && name.shardCount == 1)
          if (_file(id, model.sha, files[name.path]!) case final file?)
            RepoProjector(
              repo: repo,
              revision: model.sha,
              file: file,
              quantization: name.quantLabel,
            ),
    ];
    final notChat = notAChatModel(model.pipelineTag, repo: repo);
    final architecture = model.gguf?.architecture;
    final match = switch (architecture) {
      null => null,
      final architecture => profileFor(architecture, model.gguf?.chatTemplate),
    };
    final quants = [
      for (final assembly in assembler.assemblies)
        ?_quantOf(id, model.sha, assembly, files),
    ]..sort((first, second) => first.sizeBytes.compareTo(second.sizeBytes));
    return switch (match) {
      _ when assembler.isEmpty && projectors.isEmpty => RepoNoQuants(
        repo: repo,
        reason: const NoGgufFiles(),
      ),
      _ when quants.isEmpty && projectors.isEmpty => RepoNoQuants(
        repo: repo,
        reason: NoSupportedQuants(assembler.labels),
      ),
      _ => RepoResolved(
        repo: repo,
        revision: model.sha,
        architecture: architecture,
        profile: switch (match) {
          ProfileMatched(:final profile) => profile,
          _ => null,
        },
        unrunnable: quants.isEmpty
            ? null
            : notChat ??
                  switch (match) {
                    ProfileUnmatched(:final reason) => reason,
                    _ => null,
                  },
        contextLength: model.gguf?.contextLength,
        parameterCount: model.gguf?.total,
        quants: quants,
        projectors: projectors,
      ),
    };
  }

  RepoQuant? _quantOf(
    RepoId id,
    String? revision,
    GgufAssembly assembly,
    Map<String, SiblingInfo> listing,
  ) {
    final files = assembly.sources.map((path) => listing[path]!);
    if (assembly.requiresChecksums && files.any((f) => f.lfs == null)) {
      return null;
    }
    final label = assembly.first.quantLabel ?? '';
    final type = QuantType.fromLabel(label);
    final sized = [for (final file in files) ?_file(id, revision, file)];
    if (sized.length != assembly.sources.length) return null;
    return RepoQuant(
      repo: id.fullName,
      revision: revision,
      label: label.isEmpty ? assembly.first.baseName : label,
      type: type,
      files: sized,
    );
  }

  RepoFile? _file(RepoId id, String? revision, SiblingInfo file) {
    final size = file.lfs?.size ?? file.size;
    if (size == null || size <= 0) return null;
    return RepoFile(
      path: file.relativeFilename,
      url: _hub.resolveFileUrl(
        id,
        file.relativeFilename,
        revision: revision ?? 'main',
      ),
      sizeBytes: size,
      sha256: file.lfs?.sha256,
    );
  }
}
