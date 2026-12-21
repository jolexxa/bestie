import 'dart:io' show Platform;

import 'package:agents_use_case/agents_use_case.dart';
import 'package:arxiv_client/arxiv_client.dart';
import 'package:arxiv_tools/arxiv_tools.dart';
import 'package:bestie/src/app/tools/process_host_builder.dart';
import 'package:bestie_edit/bestie_edit.dart';
import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart';
import 'package:calculator_tools/calculator_tools.dart';
import 'package:config_repository/config_repository.dart';
import 'package:curl_impersonate_dart/curl_impersonate_dart.dart';
import 'package:date_time_tools/date_time_tools.dart';
import 'package:edit_data_source/edit_data_source.dart';
import 'package:file/local.dart' show LocalFileSystem;
import 'package:files_data_source/files_data_source.dart';
import 'package:fs_tools/fs_tools.dart';
import 'package:isolate_worker/isolate_worker.dart';
import 'package:metasearch_client/metasearch_client.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tool_worker_pool/tool_worker_pool.dart';
import 'package:tools_use_case/tools_use_case.dart';
import 'package:web_fetch_tools/web_fetch_tools.dart';
import 'package:web_page_client/web_page_client.dart';
import 'package:web_search_tools/web_search_tools.dart';
import 'package:wikimedia_client/wikimedia_client.dart';
import 'package:wikipedia_tools/wikipedia_tools.dart';

ToolWorkerPool buildToolWorkers({
  required OSPlatform platform,
  required String workingDirectory,
  required ConfigRepository config,
  required ToolsConfigKeys configKeys,
  required String editorPath,
  required ProcessHostLocation processHost,
}) {
  final workerConfig = ToolWorkerConfig(
    workingDirectory: workingDirectory,
    curlLibraryPath: platform.curlLibraryPath,
    caCertPath: platform.caCertPath,
    editorPath: editorPath,
    processHost: processHost,
    paths: platform.paths,
    toolCacheChars: config.resolve(configKeys.toolCacheChars.global),
  );

  return ToolWorkerPool(
    spawnWorker: () => ToolIsolateWorker.spawn(
      handler: _workerHandler(workerConfig),
    ),
    size: config
        .resolve(configKeys.concurrentTools.global)
        .clamp(minConcurrentTools, maxConcurrentTools),
  );
}

IsolateCommandHandler<ToolWorkRequest, JobOutcome> _workerHandler(
  ToolWorkerConfig config,
) {
  final utility = ToolCommandHandler(
    config: config,
    toolboxFactory: buildToolbox,
  );
  late final images = ImageCommandHandler(_fsTools(config, _files(config)));
  return (request, context) => request.invocation.toolName == viewImageName
      ? images(
          request,
          context.cancellationToken.cancelled,
          report: (update) => request.report(context, update),
        )
      : utility(request, context);
}

FilesDataSource _files(ToolWorkerConfig config) => FilesDataSource(
  fileSystem: const LocalFileSystem(),
  workingDirectory: config.workingDirectory,
  headCacheChars: config.toolCacheChars,
);

FsTools _fsTools(ToolWorkerConfig config, FilesDataSource files) => FsTools(
  editor: EditDataSource(
    program: EditProgram(
      host: buildProcessHost(config.processHost),
      path: config.editorPath,
      environment: Platform.environment,
    ),
  ),
  files: files,
);

/// Builds the tools a worker runs with, on the worker.
Toolbox buildToolbox(ToolWorkerConfig config) {
  final webClient = CurlImpersonateClient(
    libraryPath: config.curlLibraryPath,
    caCertPath: config.caCertPath,
  );
  final files = _files(config);
  return Toolbox(
    fsTools: _fsTools(config, files),
    webSearchTools: WebSearchTools(
      search: MetasearchClient(client: webClient),
      files: files,
    ),
    webFetchTools: WebFetchTools(
      pages: WebPageClient(client: webClient),
      files: files,
    ),
    wikipediaTools: WikipediaTools(
      wikipedia: WikimediaClient(client: webClient),
      files: files,
    ),
    arxivTools: ArxivTools(
      arxiv: ArxivSearchClient(client: webClient),
      files: files,
    ),
    calculator: const Calculator(),
    dateTime: const DateTimeTools(),
  );
}
