import 'dart:async';

import 'package:command_protocol/command_protocol.dart';
import 'package:command_protocol/testing.dart';
import 'package:commands_use_case/commands_use_case.dart';
import 'package:test/test.dart';

import '../helpers.dart';

final class _LaunchContext extends CommandLaunchContext {
  const _LaunchContext(this.scope);

  final String scope;
}

final class _OtherContext extends CommandLaunchContext {
  const _OtherContext();
}

void main() {
  group('CommandsUseCase direct open', () {
    test(
      'opens a collecting command directly with its launch context',
      () async {
        const model = ParamKey<String>('model');
        final contexts = <CommandLaunchContext?>[];
        final command = Command(
          id: 'provider.select_model',
          title: 'Select model',
          description: '',
          group: 'Provider',
          availability: alwaysAvailable(),
          body: CommandFlow(
            nextWithContext: (answers, context) {
              contexts.add(context);
              return answers.maybe(model) == null
                  ? ChoiceParam<String>.scoped(
                      key: model,
                      label: 'Model',
                      chips: const [
                        OptionChip(label: 'All'),
                        OptionChip(label: 'OpenRouter', value: 'openrouter'),
                      ],
                      listing: (scope) => Stream.value([
                        Option(value: '$scope:model', label: 'Model'),
                      ]),
                      initialScope: (context as _LaunchContext?)?.scope,
                    )
                  : null;
            },
            acceptsLaunchContext: (context) => context is _LaunchContext,
            invoke: (_) async => const CommandRan(),
          ),
        );
        final useCase = sessionOf([command], open: false);

        final result = useCase.openRequest(
          const CommandOpenRequest(
            'provider.select_model',
            launchContext: _LaunchContext('openrouter'),
          ),
        );

        expect(result, isA<CommandOpened>());
        expect(contexts, [isA<_LaunchContext>()]);
        final collecting = collectingOf(useCase);
        expect(collecting.command, same(command));
        expect((collecting.param as ChoiceParam<String>).scope, 'openrouter');
        await settle();
        expect(collectingOf(useCase).options.single.value, 'openrouter:model');

        useCase.submitChoice(collectingOf(useCase).options.single);
        await settle();
        expect(useCase.session, isA<CommandSessionClosed>());

        final reopened = useCase.openRequest(
          const CommandOpenRequest('provider.select_model'),
        );
        expect(reopened, isA<CommandOpened>());
        expect(contexts.last, isNull);
        expect(
          (collectingOf(useCase).param as ChoiceParam<String>).scope,
          isNull,
          reason: 'launch context is one-shot',
        );
        await useCase.dispose();
      },
    );

    test('directly opens an existing pane command', () async {
      final pane = PaneHarness(title: 'Installed');
      addTearDown(pane.close);
      final command = simpleCommand('models.installed', pane: pane.pane);
      final useCase = sessionOf([command], open: false);

      expect(
        useCase.openRequest(const CommandOpenRequest('models.installed')),
        isA<CommandOpened>(),
      );
      expect(paneOf(useCase).visible.pane, same(pane.pane));
      expect(pane.watched, isTrue);
      await useCase.dispose();
    });

    test('rejects unknown, unavailable, and unsupported requests', () async {
      var invoked = false;
      final unavailable = simpleCommand(
        'provider.select_model',
        availability: Stream.value(const Unavailable('turn in progress')),
        invoke: (_) async {
          invoked = true;
          return const CommandRan();
        },
      );
      final ordinary = simpleCommand(
        'provider.reconnect',
        invoke: (_) async {
          invoked = true;
          return const CommandRan();
        },
      );
      final useCase = sessionOf([unavailable, ordinary], open: false);
      await settle();

      final unknown = useCase.openRequest(
        const CommandOpenRequest('provider.missing'),
      );
      expect(
        unknown,
        isA<CommandOpenRejected>().having(
          (result) => result.failure,
          'failure',
          CommandOpenFailure.unknownCommand,
        ),
      );

      final busy = useCase.openRequest(
        const CommandOpenRequest('provider.select_model'),
      );
      expect(
        busy,
        isA<CommandOpenRejected>()
            .having(
              (result) => result.failure,
              'failure',
              CommandOpenFailure.unavailable,
            )
            .having((result) => result.reason, 'reason', 'turn in progress'),
      );

      final unsupported = useCase.openRequest(
        const CommandOpenRequest(
          'provider.reconnect',
          launchContext: _OtherContext(),
        ),
      );
      expect(
        unsupported,
        isA<CommandOpenRejected>().having(
          (result) => result.failure,
          'failure',
          CommandOpenFailure.unsupportedLaunchContext,
        ),
      );
      expect(useCase.session, isA<CommandSessionClosed>());
      expect(invoked, isFalse);
      await useCase.dispose();
    });

    test('rejects a context the flow does not accept', () async {
      final command = Command(
        id: 'provider.select_model',
        title: 'Select model',
        description: '',
        group: 'Provider',
        availability: alwaysAvailable(),
        body: CommandFlow(
          nextWithContext: (_, _) => const TextParam(
            key: ParamKey<String>('model'),
            label: 'Model',
          ),
          acceptsLaunchContext: (context) => context is _LaunchContext,
          invoke: (_) async => const CommandRan(),
        ),
      );
      final useCase = sessionOf([command], open: false);

      final result = useCase.openRequest(
        const CommandOpenRequest(
          'provider.select_model',
          launchContext: _OtherContext(),
        ),
      );

      expect(
        result,
        isA<CommandOpenRejected>().having(
          (result) => result.failure,
          'failure',
          CommandOpenFailure.unsupportedLaunchContext,
        ),
      );
      expect(useCase.session, isA<CommandSessionClosed>());
      await useCase.dispose();
    });

    test(
      'rejects duplicate requests without replacing the active flow',
      () async {
        const answer = ParamKey<String>('answer');
        final command = simpleCommand(
          'a.one',
          next: (_) => const TextParam(key: answer, label: 'Answer'),
        );
        final useCase = sessionOf([command], open: false);
        expect(
          useCase.openRequest(const CommandOpenRequest('a.one')),
          isA<CommandOpened>(),
        );
        final before = useCase.session;

        final duplicate = useCase.openRequest(
          const CommandOpenRequest('a.one'),
        );

        expect(
          duplicate,
          isA<CommandOpenRejected>().having(
            (result) => result.failure,
            'failure',
            CommandOpenFailure.sessionAlreadyOpen,
          ),
        );
        expect(useCase.session, same(before));
        await useCase.dispose();
      },
    );

    test('directly invokes a parameterless command', () async {
      var invoked = false;
      final command = simpleCommand(
        'a.one',
        invoke: (_) async {
          invoked = true;
          return const CommandRan();
        },
      );
      final useCase = sessionOf([command], open: false);

      expect(
        useCase.openRequest(const CommandOpenRequest('a.one')),
        isA<CommandOpened>(),
      );
      await settle();
      expect(invoked, isTrue);
      expect(useCase.session, isA<CommandSessionClosed>());
      await useCase.dispose();
    });
  });
}
