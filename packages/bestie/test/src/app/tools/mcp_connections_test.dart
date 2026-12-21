import 'dart:async';

import 'package:agents_use_case/agents_use_case.dart';
import 'package:bestie/src/app/tools/mcp_connections.dart';
import 'package:mcp_repository/mcp_repository.dart';
import 'package:mcp_use_case/mcp_use_case.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _Repository extends Mock implements McpRepository {}

void main() {
  final servers = [
    McpServer('notes', McpStdio(command: 'notes', args: [], environment: {})),
    McpServer('notes-alt', McpHttp('https://host/mcp', {})),
    McpServer('legacy', McpSse('https://host/events', {})),
  ];
  const tool = McpTool('list', 'List', {'type': 'object'});
  const name = 'mcp__notes__list';
  final launch = McpLaunch(servers, {});
  late McpConnections connections;
  late Map<String, _Repository> repositories;
  late List<String> closed;
  setUp(() {
    closed = [];
    repositories = {};
    for (final server in servers) {
      final repo = repositories[server.name] = _Repository();
      when(
        () => repo.connect(cancelled: any(named: 'cancelled')),
      ).thenAnswer((_) async => const McpConnected());
      when(() => repo.tools).thenReturn({'mcp__${server.name}__list': tool});
      when(repo.dispose).thenAnswer((_) async => closed.add(server.name));
    }
    connections = McpConnections((server) => repositories[server.name]!);
    addTearDown(connections.dispose);
  });

  test(
    'interactive startup rejects only the conflicting server',
    () async {
      when(
        () => repositories['notes-alt']!.tools,
      ).thenReturn({name: tool, 'unique': tool});
      final result =
          await connections.open(
                McpLaunch(servers, {
                  'off': const McpRejected('Missing variable KEY'),
                }),
                mode: McpStartupMode.interactive,
              )
              as McpStarted;
      expect(closed, ['notes-alt']);
      expect(result.status['notes-alt'], isA<McpRejected>());
      expect(result.status['off'], isA<McpRejected>());
      expect((result.status['legacy']! as McpAdmitted).count, 1);
      for (final catalog in [result.tools.primary, result.tools.subagent]) {
        expect(catalog.definitionFor(name), isNotNull);
        expect(catalog.definitionFor('mcp__legacy__list'), isNotNull);
        expect(catalog.definitionFor('unique'), isNull);
      }
      expect(result.tools.subagent.definitionFor(agentStartName), isNull);
      await connections.dispose();
      expect(closed, ['notes-alt', 'legacy', 'notes']);
    },
  );

  test(
    'an unavailable server and a built-in conflict leave settings usable',
    () async {
      when(
        () =>
            repositories['notes']!.connect(cancelled: any(named: 'cancelled')),
      ).thenAnswer((_) async => const McpConnectionFailed('Unavailable'));
      when(
        () => repositories['notes-alt']!.tools,
      ).thenReturn({agentStartName: tool});
      final result =
          await connections.open(launch, mode: McpStartupMode.interactive)
              as McpStarted;
      expect(result.status['notes'], isA<McpRejected>());
      expect(result.status['notes-alt'], isA<McpRejected>());
      expect(result.status['legacy'], isA<McpAdmitted>());
      expect(closed, ['notes', 'notes-alt']);
    },
  );

  test(
    'strict startup stops at a collision and unwinds',
    () async {
      when(() => repositories['notes-alt']!.tools).thenReturn({name: tool});
      expect(
        await connections.open(launch, mode: McpStartupMode.strict),
        isA<McpStartupFailed>(),
      );
      verifyNever(
        () =>
            repositories['legacy']!.connect(cancelled: any(named: 'cancelled')),
      );
      await connections.dispose();
      expect(closed, ['notes-alt', 'notes']);
    },
  );

  for (final mode in McpStartupMode.values) {
    test(
      'disconnection during $mode discovery prevents any further launch',
      () async {
        final cancelled = Completer<void>();
        final started = Completer<void>();
        when(
          () => repositories['notes-alt']!.connect(
            cancelled: any(named: 'cancelled'),
          ),
        ).thenAnswer((call) async {
          started.complete();
          await (call.namedArguments[#cancelled] as Future<void>);
          return const McpConnectionCancelled();
        });
        final opening = connections.open(
          launch,
          mode: mode,
          cancelled: cancelled.future,
        );
        await started.future;
        cancelled.complete();
        expect(await opening, isA<McpStartupCancelled>());
        await connections.dispose();
        expect(closed, ['notes-alt', 'notes']);
        verifyNever(
          () => repositories['legacy']!.connect(
            cancelled: any(named: 'cancelled'),
          ),
        );
      },
    );
  }
}
