import 'dart:convert';

import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:local_server_protocol/src/models/model_reasoning.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

Map<String, Object?> _wire(String json) =>
    jsonDecode(json) as Map<String, Object?>;

const _entry = ModelIndexEntry(
  localId: 'qwen3-4b-1a2b3c4d',
  files: [
    IndexedFile(
      path: '/models/Qwen3-4B-Q4_K_M.gguf',
      size: 2500000000,
      modifiedMicros: 0,
    ),
  ],
  displayName: 'Qwen3 4B',
  profileId: ModelProfileId.qwen3,
  architecture: 'qwen3',
  fileType: 'Q4_K_M',
  sizeBytes: 2500000000,
  parameterCount: 4000000000,
  trainedContextLength: 40960,
  reasoning: ModelReasoningToggle(),
  defaultSampling: ModelSamplingDefaults(
    temperature: 0.6,
    topK: 20,
    topP: 0.95,
    minP: 0,
    penaltyRepeat: 1.1,
    penaltyLastN: 64,
  ),
  provenance: ModelDownloaded(
    repo: 'Qwen/Qwen3-4B-GGUF',
    revision: 'main',
    file: 'Qwen3-4B-Q4_K_M.gguf',
  ),
  fingerprint: '1a2b3c4d',
);

void main() {
  test('GPU commands and acknowledgements round trip with operation IDs', () {
    const call = ToolCallIdentity(
      conversationId: 'session',
      agentId: 'worker',
      responseId: 'response',
      callId: 'call',
    );
    for (final block in <GpuBlock>[
      const GpuStateUnreadable('corrupt'),
      const GpuHold(token: 'reservation', identity: call),
    ]) {
      final opening = SessionOpened(ownerToken: 'session', gpuBlock: block);
      expect(SessionEventMapper.fromJson(opening.toJson()), opening);
    }
    for (final command in <GpuCommand>[
      const BindGpuCall(id: 42, identity: call),
      const ReleaseGpuCall(id: 42, identity: call),
      const RecoverGpu(id: 42, token: 'token'),
      const ReserveGpu(id: 42, maxSnapshotBytes: 1024),
      const ReturnGpu(id: 42),
    ]) {
      expect(GpuCommandMapper.fromJson(command.toJson()), command);
    }
    for (final reply in <GpuReply>[
      const GpuCallRecorded(id: 42, identity: call, released: true),
      const GpuReserved(id: 42, snapshotBytes: 123),
      const GpuReturned(id: 42),
      const GpuRefused(id: 42, message: 'busy'),
      const GpuRecoveryRequired(id: 42, message: 'reload failed'),
    ]) {
      expect(GpuReplyMapper.fromJson(reply.toJson()), reply);
    }
  });

  test('reasoning efforts honor explicit defaults and fall back to medium', () {
    const chosen = ModelReasoningEfforts(
      efforts: ['low', 'high'],
      defaultEffort: 'high',
    );
    const standard = ModelReasoningEfforts(efforts: ['low', 'medium']);
    expect(chosen.effectiveDefault, 'high');
    expect(standard.effectiveDefault, 'medium');
  });
  test(
    'image load tag follows the published identity across status messages',
    () {
      const published = IndexPublished(
        ModelIndex(version: ModelIndex.currentVersion, models: [_entry]),
      );
      final entry = published.index.models.single;
      expect(entry.path, entry.files.first.path);
      final load = ModelLoadRequest(identity: entry.identity, maxAgents: 1);
      final ready = ModelReady(
        identity: load.identity,
        contextSize: 2048,
        maxAgents: 1,
        deviceBytes: 0,
      );
      final failed = ModelFailed(
        identity: load.identity,
        reason: const IndexPublicationFailed('disk').reason,
      );
      expect([
        load.localId,
        ready.localId,
        failed.localId,
      ], everyElement(entry.localId));
      expect(ready.identity.imageLoadTag, load.identity.imageLoadTag);
      expect(
        ready.identity.imageLoadTag,
        isNot(load.identity.copyWith(revision: 'new').imageLoadTag),
      );
    },
  );

  group('routes', () {
    test('name the bestie extensions', () {
      expect(bestieProtocolVersion, 7);
      expect(bestieAgentHeader, 'X-Bestie-Agent');
      expect(bestieOwnerHeader, 'X-Bestie-Owner');
      expect(bestieOwnerPidHeader, 'X-Bestie-Pid');
      expect(bestieChatTemplateKwargsField, 'chat_template_kwargs');
      expect(bestieEnableThinkingKey, 'enable_thinking');
      expect(bestieHealthPath, '/bestie/v1/health');
      expect(bestieSessionPath, '/bestie/v1/session');
      expect(bestieModelPath, '/bestie/v1/model');
      expect(bestieAgentPath('subagent:2'), '/bestie/v1/agents/subagent%3A2');
    });
  });

  group('SessionEvent', () {
    const events = <SessionEvent>[
      SessionOpened(ownerToken: 'token'),
      PoolSnapshotEvent(
        contextSize: 32768,
        maxAgents: 4,
        agents: [
          PoolAgent(
            id: 'primary:1',
            kind: AgentLeaseKind.primary,
            claimedTokens: 0,
            usedTokens: 1200,
          ),
          PoolAgent(
            id: 'subagent:2',
            kind: AgentLeaseKind.subagent,
            claimedTokens: 8192,
            usedTokens: 300,
          ),
        ],
        borrowedTokens: 8192,
      ),
      ModelStatusEvent(status: ModelUnloaded()),
      ModelStatusEvent(status: ModelFitting(localId: 'qwen3-4b-1a2b3c4d')),
      ModelStatusEvent(
        status: ModelLoading(localId: 'qwen3-4b-1a2b3c4d', progress: 0.5),
      ),
      ModelStatusEvent(
        status: ModelReady(
          identity: LocalLoadIdentity(
            localId: 'qwen3-4b-1a2b3c4d',
            profileId: ModelProfileId.qwen3,
            revision: 'v1',
          ),
          contextSize: 32768,
          maxAgents: 4,
          deviceBytes: 3000000000,
        ),
      ),
      ModelStatusEvent(
        status: ModelFailed(
          identity: LocalLoadIdentity(
            localId: 'qwen3-4b-1a2b3c4d',
            profileId: ModelProfileId.qwen3,
            revision: 'v1',
          ),
          reason: 'out of memory',
        ),
      ),
      SessionClosing(reason: ServerStopReason.dependencyLost),
    ];

    test('round-trips every event through its base type', () {
      for (final event in events) {
        expect(SessionEventMapper.fromJson(event.toJson()), event);
      }
    });

    test('tags each event with its type', () {
      expect(
        [for (final event in events) _wire(event.toJson())['type']],
        [
          'session_opened',
          'pool_snapshot',
          'model_status',
          'model_status',
          'model_status',
          'model_status',
          'model_status',
          'session_closing',
        ],
      );
      expect(_wire(events[1].toJson())['borrowed_tokens'], 8192);
      expect(
        SessionEventMapper.fromJson(
          '{"type":"pool_snapshot","context_size":1,"max_agents":1,'
          '"agents":[]}',
        ),
        isA<PoolSnapshotEvent>().having(
          (pool) => pool.borrowedTokens,
          'borrowed tokens of an older server',
          0,
        ),
      );
      expect(_wire(events[1].toJson())['agents'], [
        {
          'id': 'primary:1',
          'kind': 'primary',
          'claimed_tokens': 0,
          'used_tokens': 1200,
          'pending_tokens': 0,
        },
        {
          'id': 'subagent:2',
          'kind': 'subagent',
          'claimed_tokens': 8192,
          'used_tokens': 300,
          'pending_tokens': 0,
        },
      ]);
      expect(_wire(events[5].toJson())['status'], {
        'state': 'ready',
        'placement': null,
        'identity': {
          'local_id': 'qwen3-4b-1a2b3c4d',
          'profile_id': 'qwen3',
          'revision': 'v1',
          'projector': null,
        },
        'context_size': 32768,
        'max_agents': 4,
        'device_bytes': 3000000000,
      });
    });

    test('vision requires a projector, placement and image formatter', () {
      const ready = ModelReady(
        identity: LocalLoadIdentity(
          localId: 'q',
          profileId: ModelProfileId.qwen4exp,
          revision: 'v',
          projector: ProjectorIdentity(id: 'p', revision: 'p1'),
        ),
        placement: ProjectorPlacement.cpu,
        contextSize: 4096,
        maxAgents: 1,
        deviceBytes: 1,
      );
      final received = ModelStatusMapper.fromJson(ready.toJson()) as ModelReady;
      expect(received.placement, ProjectorPlacement.cpu);
      expect(received.supportsImages, isTrue);
      expect(ready.copyWith(placement: null).supportsImages, isFalse);
      expect(
        ready
            .copyWith(
              identity: ready.identity.copyWith(
                profileId: ModelProfileId.gemma4,
              ),
            )
            .supportsImages,
        isFalse,
      );
      expect(
        ready
            .copyWith(identity: ready.identity.copyWith(projector: null))
            .supportsImages,
        isFalse,
      );
    });

    test('round-trips a model status on its own', () {
      const status = ModelLoading(localId: 'qwen3', progress: 0.25);

      expect(_wire(status.toJson()), {
        'state': 'loading',
        'projector_id': null,
        'local_id': 'qwen3',
        'progress': 0.25,
      });
      expect(ModelStatusMapper.fromJson(status.toJson()), status);
    });
  });

  group('BestieServerExitCode', () {
    test('names the codes the engine ends the server with', () {
      expect(
        {for (final exit in BestieServerExitCode.values) exit.code: exit},
        {
          70: BestieServerExitCode.engineFailed,
          72: BestieServerExitCode.librariesMissing,
        },
      );
    });

    test('finds an exit by its code', () {
      expect(
        BestieServerExitCode.of(72),
        BestieServerExitCode.librariesMissing,
      );
      expect(BestieServerExitCode.of(0), isNull);
    });

    test('shares no code with the codes every server ends with', () {
      expect(
        BestieServerExitCode.values.map((exit) => ServerExitCode.of(exit.code)),
        everyElement(isNull),
      );
    });
  });

  group('ServerError', () {
    test('round-trips a busy server with its status code', () {
      const busy = ServerBusy(ownerPid: 7);

      expect(ServerBusy.statusCode, 409);
      expect(_wire(busy.toJson()), {'error': 'server_busy', 'owner_pid': 7});
      expect(ServerErrorMapper.fromJson(busy.toJson()), busy);
    });
  });

  group('agent leases', () {
    test('round-trips an open request', () {
      const request = AgentOpenRequest(kind: AgentLeaseKind.subagent);

      expect(_wire(request.toJson()), {'kind': 'subagent'});
      expect(AgentOpenRequestMapper.fromJson(request.toJson()), request);
      expect(
        AgentOpenRequestMapper.fromJson(
          const AgentOpenRequest(kind: AgentLeaseKind.primary).toJson(),
        ),
        const AgentOpenRequest(kind: AgentLeaseKind.primary),
      );
    });

    test('round-trips every open result', () {
      const results = <AgentOpenResult>[
        AgentOpened(claimedTokens: 8192),
        AgentNoCapacity(),
        AgentInsufficientClaim(),
      ];

      expect(
        [for (final result in results) _wire(result.toJson())],
        [
          {'result': 'opened', 'claimed_tokens': 8192},
          {'result': 'no_capacity'},
          {'result': 'insufficient_claim'},
        ],
      );
      for (final result in results) {
        expect(AgentOpenResultMapper.fromJson(result.toJson()), result);
      }
    });
  });

  group('ModelLoadRequest', () {
    test('round-trips with and without a context cap', () {
      const capped = ModelLoadRequest(
        identity: LocalLoadIdentity(
          localId: 'qwen3-4b-1a2b3c4d',
          profileId: ModelProfileId.qwen3,
          revision: 'v1',
        ),
        maxAgents: 4,
        contextCap: 16384,
        kvCacheType: KvCacheType.q4_0,
      );
      const uncapped = ModelLoadRequest(
        identity: LocalLoadIdentity(
          localId: 'qwen3-4b-1a2b3c4d',
          profileId: ModelProfileId.qwen3,
          revision: 'v1',
        ),
        maxAgents: 2,
      );

      expect(_wire(capped.toJson()), {
        'identity': {
          'local_id': 'qwen3-4b-1a2b3c4d',
          'profile_id': 'qwen3',
          'revision': 'v1',
          'projector': null,
        },
        'max_agents': 4,
        'context_cap': 16384,
        'kv_cache_type': 'q4_0',
      });
      expect(ModelLoadRequestMapper.fromJson(capped.toJson()), capped);
      expect(ModelLoadRequestMapper.fromJson(uncapped.toJson()), uncapped);
    });

    test('reads a request without a KV cache type as q8_0', () {
      final request = ModelLoadRequestMapper.fromMap({
        'identity': {
          'local_id': 'qwen3-4b-1a2b3c4d',
          'profile_id': 'qwen3',
          'revision': 'v1',
          'projector': null,
        },
        'max_agents': 1,
      });
      expect(request.kvCacheType, KvCacheType.q8_0);
    });
  });

  group('ModelIndex', () {
    test('round-trips every reasoning capability and provenance', () {
      final index = ModelIndex(
        version: ModelIndex.currentVersion,
        models: [
          _entry,
          _entry.copyWith(
            localId: 'gpt-oss-20b-00ff00ff',
            parameterCount: null,
            reasoning: const ModelReasoningEfforts(
              efforts: ['low', 'medium', 'high'],
            ),
            defaultSampling: const ModelSamplingDefaults(),
            provenance: const ModelScanned(root: '/models'),
          ),
          _entry.copyWith(reasoning: const ModelReasoningNone()),
          _entry.copyWith(reasoning: const ModelReasoningAlways()),
          _entry.copyWith(
            reasoning: const ModelReasoningEfforts(
              efforts: ['low', 'high', 'xhigh'],
              canDisable: true,
              defaultEffort: 'high',
            ),
          ),
          _entry.copyWith(
            provenance: const ModelDownloaded(repo: 'a/b', file: 'c.gguf'),
          ),
        ],
      );

      expect(ModelIndex.fileName, 'index.json');
      expect(ModelIndexMapper.fromJson(index.toJson()), index);
    });

    test('writes optional effort capabilities only when they differ', () {
      const legacy = ModelReasoningEfforts(efforts: ['low', 'medium', 'high']);
      const qwen = ModelReasoningEfforts(
        efforts: ['low', 'high', 'xhigh'],
        canDisable: true,
        defaultEffort: 'high',
      );

      expect(_wire(legacy.toJson()), {
        'kind': 'efforts',
        'efforts': ['low', 'medium', 'high'],
      });
      expect(_wire(qwen.toJson()), {
        'kind': 'efforts',
        'efforts': ['low', 'high', 'xhigh'],
        'can_disable': true,
        'default_effort': 'high',
      });
      expect(ModelReasoningMapper.fromJson(qwen.toJson()), qwen);
    });

    test('writes entries in snake case with tagged unions', () {
      expect(_wire(_entry.toJson()), {
        'local_id': 'qwen3-4b-1a2b3c4d',
        'files': [
          {
            'path': '/models/Qwen3-4B-Q4_K_M.gguf',
            'size': 2500000000,
            'modified_micros': 0,
          },
        ],
        'projector': null,
        'unavailable_projector_id': null,
        'display_name': 'Qwen3 4B',
        'profile_id': 'qwen3',
        'architecture': 'qwen3',
        'file_type': 'Q4_K_M',
        'size_bytes': 2500000000,
        'trained_context_length': 40960,
        'reasoning': {'kind': 'toggle'},
        'default_sampling': {
          'temperature': 0.6,
          'top_k': 20,
          'top_p': 0.95,
          'min_p': 0,
          'penalty_repeat': 1.1,
          'penalty_last_n': 64,
        },
        'provenance': {
          'source': 'downloaded',
          'repo': 'Qwen/Qwen3-4B-GGUF',
          'revision': 'main',
          'file': 'Qwen3-4B-Q4_K_M.gguf',
        },
        'fingerprint': '1a2b3c4d',
        'parameter_count': 4000000000,
      });
    });

    test('binds every file and the projector without sending paths', () {
      const other = IndexedFile(
        path: '/two.gguf',
        size: 30,
        modifiedMicros: 20,
      );
      final split = _entry.copyWith(files: [..._entry.files, other]);
      final changed = split.copyWith(
        files: [..._entry.files, other.copyWith(modifiedMicros: 21)],
      );
      expect(split.identity, isNot(changed.identity));
      final paired = _entry.copyWith(
        projector: const IndexedProjector(id: 'vision', file: other),
      );
      final request = ModelLoadRequest(identity: paired.identity, maxAgents: 1);
      expect(request.toJson(), isNot(contains('.gguf')));
      expect(
        ModelLoadRequestMapper.fromJson(request.toJson()).identity,
        paired.identity,
      );
      expect(paired.identity, isNot(_entry.identity));
      expect(
        paired.identity,
        isNot(
          paired
              .copyWith(
                projector: paired.projector!.copyWith(
                  file: other.copyWith(path: '/another.gguf'),
                ),
              )
              .identity,
        ),
      );
    });

    group('decode', () {
      test('rejects an older index even if it has no entries', () {
        expect(
          ModelIndex.decode('{"version":1,"models":[]}'),
          isA<ModelIndexUndecodable>(),
        );
      });
      test('reads every entry of a well-formed index', () {
        const index = ModelIndex(
          version: ModelIndex.currentVersion,
          models: [_entry],
        );

        expect(
          ModelIndex.decode(index.toJson()),
          isA<ModelIndexDecoded>()
              .having((decoded) => decoded.index, 'index', index)
              .having((decoded) => decoded.skippedEntries, 'skipped', 0),
        );
      });

      test('skips entries it cannot read and keeps the rest', () {
        final unknownProfile = _wire(_entry.toJson())
          ..['local_id'] = 'llama2-7b'
          ..['profile_id'] = 'llama2';
        final json = jsonEncode({
          'version': ModelIndex.currentVersion,
          'models': [
            unknownProfile,
            _wire(_entry.toJson()),
            'not an entry',
            {'local_id': 'half-written'},
          ],
        });

        expect(
          ModelIndex.decode(json),
          isA<ModelIndexDecoded>()
              .having((decoded) => decoded.index.models, 'models', [_entry])
              .having((decoded) => decoded.skippedEntries, 'skipped', 3),
        );
      });

      test('refuses text that is not JSON', () {
        expect(
          ModelIndex.decode('{nope'),
          isA<ModelIndexUndecodable>().having(
            (undecodable) => undecodable.message,
            'message',
            isNotEmpty,
          ),
        );
      });

      test('refuses JSON that is not an index', () {
        expect(
          ModelIndex.decode('{"version": 1}'),
          isA<ModelIndexUndecodable>(),
        );
        expect(ModelIndex.decode('[]'), isA<ModelIndexUndecodable>());
      });
    });
  });

  group('BestieModelList', () {
    test('round-trips the OpenAI listing with bestie fields', () {
      const list = BestieModelList(
        data: [
          BestieModel(
            id: 'qwen3-4b-1a2b3c4d',
            contextLength: 40960,
            created: 1700000000,
            bestie: BestieModelFacts(
              loaded: true,
              reasoning: ModelReasoningEfforts(efforts: ['low', 'high']),
              displayName: 'Qwen3 4B',
              fileType: 'Q4_K_M',
              sizeBytes: 2500000000,
            ),
          ),
        ],
      );

      expect(_wire(list.toJson()), {
        'object': 'list',
        'data': [
          {
            'id': 'qwen3-4b-1a2b3c4d',
            'object': 'model',
            'owned_by': 'bestie',
            'created': 1700000000,
            'context_length': 40960,
            'bestie': {
              'loaded': true,
              'reasoning': {
                'kind': 'efforts',
                'efforts': ['low', 'high'],
              },
              'display_name': 'Qwen3 4B',
              'file_type': 'Q4_K_M',
              'size_bytes': 2500000000,
            },
          },
        ],
      });
      expect(BestieModelListMapper.fromJson(list.toJson()), list);
    });
  });
}
