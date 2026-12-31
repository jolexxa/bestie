/// Bestie's local model library: downloads from Hugging Face, GGUFs found in
/// the user's folders, and the model index the inference server loads from.
library;

export 'package:local_server_protocol/local_server_protocol.dart'
    show IndexPublicationFailed, IndexPublicationResult, IndexPublished;

export 'src/local_models_repository.dart';
export 'src/models/gguf_assembly.dart';
export 'src/models/library_results.dart';
export 'src/models/local_model.dart';
export 'src/models/model_download.dart';
export 'src/models/model_downloads.dart';
export 'src/models/model_fit.dart';
export 'src/models/model_library.dart';
export 'src/models/model_source.dart';
export 'src/models/preferences.dart';
export 'src/models/projector_match.dart';
export 'src/models/quant_type.dart';
export 'src/models/repo_resolution.dart' hide isCompanionPath, projectorRank;
export 'src/models/repo_search.dart';
export 'src/models/unsupported_reason.dart';
export 'src/support/gguf_file_name.dart';
export 'src/support/model_family.dart'
    show
        AnyArchitecture,
        ArchitectureFamily,
        DetectedProfile,
        KnownArchitecture,
        ModelArchitecture,
        ProfileMatch,
        ProfileMatched,
        ProfileUnmatched,
        SelectedProfile;
