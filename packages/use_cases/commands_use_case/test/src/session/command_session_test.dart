import 'dart:async';

import 'package:command_protocol/command_protocol.dart';
import 'package:command_protocol/testing.dart';
import 'package:commands_use_case/commands_use_case.dart';
import 'package:test/test.dart';

import '../helpers.dart';

void main() {
  group('CommandsUseCase session', () {
    test('an async preflight can open and follow a setup pane', () async {
      final setup = PaneHarness();
      final command = simpleCommand(
        'demo.call',
        invoke: (_) async => CommandShowPane(setup.pane),
      );
      final useCase = sessionOf([command])..activate(command);
      await settle();
      expect(useCase.session, isA<CommandSessionPane>());
      expect(setup.watched, isTrue);
      await useCase.dispose();
      expect(setup.watched, isFalse);
      await setup.close();
    });

    test('starts closed and opens into browsing with the catalog', () async {
      final useCase = sessionOf([
        simpleCommand('a.one'),
        simpleCommand('b.two'),
      ], open: false);
      expect(useCase.session, isA<CommandSessionClosed>());

      useCase.open();
      final browsing = browsingOf(useCase);
      expect(browsing.entries.map((entry) => entry.command.id), [
        'a.one',
        'b.two',
      ]);
      expect(browsing.entries.first.availability, isA<Available>());
      expect(browsing.error, isNull);

      await useCase.dispose();
    });

    test('publishes once per change, current value first', () async {
      final useCase = sessionOf([simpleCommand('a.one')], open: false);
      final seen = <CommandSession>[];
      final sub = useCase.sessionStream.listen(seen.add);
      useCase.open();
      await settle();
      expect(seen, [
        isA<CommandSessionClosed>(),
        isA<CommandSessionBrowsing>(),
      ]);

      useCase
        ..end()
        ..end();
      await settle();
      expect(seen, hasLength(3));
      expect(seen.last, isA<CommandSessionClosed>());

      await sub.cancel();
      await useCase.dispose();
    });

    test(
      'a searching param re-lists per query and drops stale answers',
      () async {
        const pick = ParamKey<String>('pick');
        final queries = <String>[];
        final answers = <String, StreamController<List<Option<String>>>>{};
        Stream<List<Option<String>>> search(String query) {
          queries.add(query);
          final controller = StreamController<List<Option<String>>>();
          addTearDown(controller.close);
          answers[query] = controller;
          return controller.stream;
        }

        final command = simpleCommand(
          'c.search',
          next: (soFar) => soFar.maybe(pick) == null
              ? ChoiceParam<String>.searchable(
                  key: pick,
                  label: 'Pick',
                  search: search,
                )
              : null,
        );
        final useCase = sessionOf([command])..activate(command);
        await settle();
        expect(queries, ['']);

        answers['']!.add(const [
          Option(value: 'a', label: 'Alpha'),
          Option(value: 'b', label: 'Beta'),
        ]);
        await settle();
        expect(collectingOf(useCase).options.map((o) => o.label), [
          'Alpha',
          'Beta',
        ]);

        useCase.searchOptions('zzz');
        expect(queries, ['', 'zzz']);

        answers['']!.add(const [Option(value: 'stale', label: 'Stale')]);
        answers['zzz']!.add(const [Option(value: 'b', label: 'Beta')]);
        await settle();
        final options = collectingOf(useCase).options;
        expect(options.single.label, 'Beta');

        useCase.submitChoice(options.single);
        await settle();
        expect(useCase.session, isA<CommandSessionClosed>());

        await useCase.dispose();
      },
    );

    test('searching a fuzzy param re-lists nothing', () async {
      const pick = ParamKey<String>('pick');
      var listed = 0;
      final command = simpleCommand(
        'c.fuzzy',
        next: (soFar) => soFar.maybe(pick) == null
            ? ChoiceParam<String>(
                key: pick,
                label: 'Pick',
                options: Stream.multi((controller) {
                  listed++;
                  controller.add(const [Option(value: 'x', label: 'X')]);
                }),
              )
            : null,
      );
      final useCase = sessionOf([command])..activate(command);
      await settle();
      useCase.searchOptions('anything');
      await settle();
      expect(listed, 1);
      await useCase.dispose();
    });

    test('a scoped param re-lists per scope and drops stale scopes', () async {
      const pick = ParamKey<String>('pick');
      final scopes = <Object?>[];
      final listings = <Object?, StreamController<List<Option<String>>>>{};
      Stream<List<Option<String>>> listing(Object? scope) {
        scopes.add(scope);
        return (listings[scope] ??= StreamController()).stream;
      }

      final command = simpleCommand(
        'c.scoped',
        next: (soFar) => soFar.maybe(pick) == null
            ? ChoiceParam<String>.scoped(
                key: pick,
                label: 'Pick',
                chips: const [
                  OptionChip(label: 'All'),
                  OptionChip(label: 'Fireworks', value: 'fireworks'),
                ],
                listing: listing,
                initialScope: 'fireworks',
              )
            : null,
      );
      final useCase = sessionOf([command])..activate(command);
      await settle();
      expect(scopes, ['fireworks']);

      addTearDown(listings['fireworks']!.close);
      listings['fireworks']!.add(const [
        Option(value: 'f1', label: 'Fireworks One'),
      ]);
      await settle();
      expect(
        collectingOf(useCase).options.map((option) => option.label),
        ['Fireworks One'],
      );

      useCase.selectOptionScope(null);
      expect(scopes, ['fireworks', null]);
      expect(
        collectingOf(useCase).options,
        isEmpty,
        reason: 'the previous scope must not stay selectable while loading',
      );

      addTearDown(listings[null]!.close);
      listings['fireworks']!.add(const [
        Option(value: 'stale', label: 'Stale'),
      ]);
      listings[null]!.add(const [Option(value: 'all', label: 'All Mine')]);
      await settle();
      final options = collectingOf(useCase).options;
      expect(options.single.label, 'All Mine');

      useCase.submitChoice(options.single);
      await settle();
      expect(useCase.session, isA<CommandSessionClosed>());

      await useCase.dispose();
    });

    test('a scope the param does not offer re-lists nothing', () async {
      const pick = ParamKey<String>('pick');
      final scopes = <Object?>[];
      final command = simpleCommand(
        'c.scoped',
        next: (soFar) => soFar.maybe(pick) == null
            ? ChoiceParam<String>.scoped(
                key: pick,
                label: 'Pick',
                chips: const [OptionChip(label: 'All')],
                listing: (scope) {
                  scopes.add(scope);
                  return Stream.value(const [Option(value: 'x', label: 'X')]);
                },
              )
            : null,
      );
      final useCase = sessionOf([command])..activate(command);
      await settle();
      expect(scopes, [null]);

      useCase.selectOptionScope('nowhere');
      await settle();
      expect(scopes, [null]);

      await useCase.dispose();
    });

    test('availability streams gate entries live', () async {
      final gate = StreamController<Availability>.broadcast();
      addTearDown(gate.close);
      final useCase = sessionOf([
        simpleCommand('tools.stop', availability: gate.stream),
      ]);

      gate.add(const Unavailable('no active jobs'));
      await settle();
      final unavailable = browsingOf(useCase).entries.single.availability;
      expect(unavailable, isA<Unavailable>());
      expect((unavailable as Unavailable).reason, 'no active jobs');

      gate.add(const Available());
      await settle();
      expect(
        browsingOf(useCase).entries.single.availability,
        isA<Available>(),
      );

      await useCase.dispose();
    });

    test('availability changes while closed publish nothing', () async {
      final gate = StreamController<Availability>.broadcast();
      addTearDown(gate.close);
      final useCase = sessionOf([
        simpleCommand('a.one', availability: gate.stream),
      ], open: false);
      var published = 0;
      final sub = useCase.sessionStream.skip(1).listen((_) => published++);

      gate.add(const Unavailable('busy'));
      await settle();
      expect(published, 0);

      useCase.open();
      await settle();
      expect(
        browsingOf(useCase).entries.single.availability,
        isA<Unavailable>(),
      );

      await sub.cancel();
      await useCase.dispose();
    });

    test('dispose cancels availability subscriptions and closes', () async {
      final gate = StreamController<Availability>.broadcast();
      addTearDown(gate.close);
      final useCase = sessionOf([
        simpleCommand('a.one', availability: gate.stream),
      ]);
      expect(gate.hasListener, isTrue);
      await useCase.dispose();
      expect(gate.hasListener, isFalse);
    });

    test("entries follow their commands' statuses while browsing", () async {
      final downloads = StreamController<CommandStatus?>.broadcast();
      final server = StreamController<CommandStatus?>.broadcast();
      addTearDown(downloads.close);
      addTearDown(server.close);
      final useCase = sessionOf([
        simpleCommand('models.installed', status: downloads.stream),
        simpleCommand(
          'models.stop',
          availability: Stream.value(const Unavailable('not running')),
          status: server.stream,
        ),
      ], open: false);
      expect(downloads.hasListener, isFalse);

      useCase.open();
      expect(downloads.hasListener, isTrue);
      expect(server.hasListener, isTrue);

      downloads.add(const CommandStatus([PaneSpan('↓ 1 · 10%')], progress: .1));
      server.add(const CommandStatus([PaneSpan('⚠ in use elsewhere')]));
      await settle();
      final entries = {
        for (final entry in browsingOf(useCase).entries)
          entry.command.id: entry,
      };
      expect(entries['models.installed']!.status!.progress, .1);
      expect(entries['models.stop']!.availability, isA<Unavailable>());
      expect(
        entries['models.stop']!.status!.spans.single.text,
        '⚠ in use elsewhere',
      );

      downloads.add(null);
      server.addError(StateError('gone'));
      await settle();
      expect(browsingOf(useCase).entries.map((entry) => entry.status), [
        null,
        null,
      ]);

      await useCase.dispose();
    });

    test('leaving the command list stops following statuses', () async {
      final status = StreamController<CommandStatus?>.broadcast();
      addTearDown(status.close);
      final pane = PaneHarness();
      addTearDown(pane.close);
      final command = simpleCommand(
        'models.installed',
        status: status.stream,
        pane: pane.pane,
      );
      final useCase = sessionOf([command]);
      status.add(const CommandStatus([PaneSpan('● ready')]));
      await settle();
      expect(browsingOf(useCase).entries.single.status, isNotNull);

      useCase.activate(command);
      expect(useCase.session, isA<CommandSessionPane>());
      expect(status.hasListener, isFalse);

      useCase.back();
      expect(useCase.session, isA<CommandSessionBrowsing>());
      expect(status.hasListener, isTrue);
      expect(browsingOf(useCase).entries.single.status, isNull);

      useCase.end();
      expect(status.hasListener, isFalse);

      useCase.open();
      expect(status.hasListener, isTrue);
      await useCase.dispose();
      expect(status.hasListener, isFalse);
    });

    test('activate ignores unavailable commands', () async {
      var invoked = false;
      final gated = simpleCommand(
        'a.gated',
        availability: Stream.value(const Unavailable('nope')),
        invoke: (_) async {
          invoked = true;
          return const CommandRan();
        },
      );
      final useCase = sessionOf([gated]);
      await settle();
      useCase.activate(gated);
      await settle();
      expect(useCase.session, isA<CommandSessionBrowsing>());
      expect(invoked, isFalse);
      await useCase.dispose();
    });

    test('a zero-param command invokes and closes the session', () async {
      Answers? received;
      final command = simpleCommand(
        'tools.stop',
        invoke: (answers) async {
          received = answers;
          return const CommandRan();
        },
      );
      final useCase = sessionOf([command])..activate(command);
      expect(useCase.session, isA<CommandSessionInvoking>());
      await settle();
      expect(useCase.session, isA<CommandSessionClosed>());
      expect(received!.isEmpty, isTrue);

      useCase.open();
      expect(browsingOf(useCase).error, isNull);
      await useCase.dispose();
    });

    test('rejection surfaces its reason while browsing until the next '
        'command or opening', () async {
      final rejects = simpleCommand(
        'a.rejects',
        invoke: (_) async => const CommandRejected('stale'),
      );
      final useCase = sessionOf([rejects, simpleCommand('b.fine')])
        ..activate(rejects);
      await settle();
      expect(browsingOf(useCase).error, 'stale');

      useCase
        ..end()
        ..open();
      expect(browsingOf(useCase).error, isNull);
      await useCase.dispose();
    });

    test('a throwing invoke becomes a rejection', () async {
      final throws = simpleCommand(
        'a.throws',
        invoke: (_) async => throw StateError('boom'),
      );
      final useCase = sessionOf([throws])..activate(throws);
      await settle();
      expect(browsingOf(useCase).error, contains('boom'));
      await useCase.dispose();
    });

    test('invoking reads the running text', () async {
      final finish = Completer<CommandResult>();
      final slow = simpleCommand(
        'a.slow',
        running: 'Stopping…',
        invoke: (_) => finish.future,
      );
      final useCase = sessionOf([slow])..activate(slow);
      final invoking = useCase.session as CommandSessionInvoking;
      expect(invoking.command, same(slow));
      expect(invoking.running, 'Stopping…');
      expect(invoking.fromPane, isFalse);
      finish.complete(const CommandRan());
      await settle();
      await useCase.dispose();
    });

    test('text param validates and collects', () async {
      const name = ParamKey<String>('name');
      Answers? received;
      final command = simpleCommand(
        'a.text',
        next: (soFar) => soFar.maybe(name) == null
            ? TextParam(
                key: name,
                label: 'Name',
                validate: (value) => value.isEmpty ? 'required' : null,
              )
            : null,
        invoke: (answers) async {
          received = answers;
          return const CommandRan();
        },
      );
      final useCase = sessionOf([command])..activate(command);
      var collecting = collectingOf(useCase);
      expect(collecting.param, isA<TextParam>());
      expect(collecting.command.id, 'a.text');
      expect(collecting.fromPane, isFalse);

      useCase.submitText('');
      collecting = collectingOf(useCase);
      expect(collecting.problem, 'required');

      useCase.submitText('bessie');
      await settle();
      expect(received!.get(name), 'bessie');
      await useCase.dispose();
    });

    test('confirm param collects true on confirm, then invokes', () async {
      const confirm = ParamKey<bool>('confirm');
      Answers? received;
      final command = simpleCommand(
        'a.delete',
        next: (soFar) => soFar.maybe(confirm) == null
            ? const ConfirmParam(key: confirm, label: 'Delete?', danger: true)
            : null,
        invoke: (answers) async {
          received = answers;
          return const CommandRan();
        },
      );
      final useCase = sessionOf([command])..activate(command);
      expect(collectingOf(useCase).param, isA<ConfirmParam>());

      useCase.confirm();
      await settle();
      expect(received!.get(confirm), isTrue);
      await useCase.dispose();
    });

    test('confirm param backs out without invoking', () async {
      const confirm = ParamKey<bool>('confirm');
      var invoked = false;
      final command = simpleCommand(
        'a.delete',
        next: (soFar) => soFar.maybe(confirm) == null
            ? const ConfirmParam(key: confirm, label: 'Delete?')
            : null,
        invoke: (_) async {
          invoked = true;
          return const CommandRan();
        },
      );
      final useCase = sessionOf([command])..activate(command);
      expect(useCase.session, isA<CommandSessionCollecting>());

      useCase.back();
      await settle();
      expect(useCase.session, isA<CommandSessionBrowsing>());
      expect(invoked, isFalse);
      await useCase.dispose();
    });

    test('number params parse, bound, and stay typed', () async {
      const threads = ParamKey<int>('threads');
      const scale = ParamKey<double>('scale');
      const anyNum = ParamKey<num>('anyNum');
      Answers? received;
      final command = simpleCommand(
        'a.numbers',
        next: (soFar) {
          if (soFar.maybe(threads) == null) {
            return const NumberParam<int>(
              key: threads,
              label: 'Threads',
              min: 1,
              max: 32,
            );
          }
          if (soFar.maybe(scale) == null) {
            return const NumberParam<double>(key: scale, label: 'Scale');
          }
          if (soFar.maybe(anyNum) == null) {
            return const NumberParam<num>(key: anyNum, label: 'Any');
          }
          return null;
        },
        invoke: (answers) async {
          received = answers;
          return const CommandRan();
        },
      );
      final useCase = sessionOf([command])
        ..activate(command)
        ..submitText('abc');
      expect(collectingOf(useCase).problem, 'Enter a number');
      useCase.submitText('0');
      expect(collectingOf(useCase).problem, 'Must be at least 1');
      useCase.submitText('99');
      expect(collectingOf(useCase).problem, 'Must be at most 32');
      useCase.submitText(' 8 ');
      expect(collectingOf(useCase).problem, isNull);
      expect(collectingOf(useCase).param, isA<NumberParam<double>>());

      useCase.submitText('1.5');
      expect(collectingOf(useCase).param, isA<NumberParam<num>>());

      useCase.submitText('3');
      await settle();
      expect(received!.get(threads), 8);
      expect(received!.get(scale), 1.5);
      expect(received!.get(anyNum), 3);
      await useCase.dispose();
    });

    test('dependent choice flow: options, select, back', () async {
      const model = ParamKey<String>('model');
      const quant = ParamKey<String>('quant');
      Answers? received;
      final command = simpleCommand(
        'models.download',
        next: (soFar) {
          final chosen = soFar.maybe(model);
          if (chosen == null) {
            return ChoiceParam<String>.fixed(
              key: model,
              label: 'Model',
              options: const [
                Option(value: 'llama', label: 'Llama'),
                Option(value: 'mistral', label: 'Mistral'),
              ],
            );
          }
          if (soFar.maybe(quant) == null) {
            return ChoiceParam<String>.fixed(
              key: quant,
              label: 'Quant for $chosen',
              options: const [
                Option(value: 'q4', label: 'Q4_K_M'),
                Option(value: 'q8', label: 'Q8_0'),
              ],
            );
          }
          return null;
        },
        invoke: (answers) async {
          received = answers;
          return const CommandRan();
        },
      );
      final useCase = sessionOf([command])..activate(command);
      await settle();
      var collecting = collectingOf(useCase);
      expect(collecting.options.map((o) => o.label), ['Llama', 'Mistral']);

      useCase.submitChoice(collecting.options.last);
      await settle();
      collecting = collectingOf(useCase);
      expect(collecting.param.label, 'Quant for mistral');
      expect(collecting.options, hasLength(2));

      useCase.back();
      await settle();
      collecting = collectingOf(useCase);
      expect(collecting.param.label, 'Model');
      expect(collecting.options, hasLength(2));

      useCase.back();
      expect(useCase.session, isA<CommandSessionBrowsing>());

      useCase.activate(command);
      await settle();
      useCase.submitChoice(collectingOf(useCase).options.first);
      await settle();
      useCase.submitChoice(collectingOf(useCase).options.last);
      await settle();
      expect(received!.get(model), 'llama');
      expect(received!.get(quant), 'q8');
      await useCase.dispose();
    });

    test('multi-choice enforces bounds and listed indexes, and stays '
        'typed', () async {
      const files = ParamKey<List<String>>('files');
      Answers? received;
      final command = simpleCommand(
        'a.multi',
        next: (soFar) => soFar.maybe(files) == null
            ? MultiChoiceParam<String>.fixed(
                key: files,
                label: 'Files',
                min: 1,
                max: 2,
                options: const [
                  Option(value: 'a', label: 'a.md'),
                  Option(value: 'b', label: 'b.md'),
                  Option(value: 'c', label: 'c.md'),
                ],
              )
            : null,
        invoke: (answers) async {
          received = answers;
          return const CommandRan();
        },
      );
      final useCase = sessionOf([command])..activate(command);
      await settle();

      useCase.submitChoices(const []);
      expect(collectingOf(useCase).problem, 'Pick at least 1');

      useCase.submitChoices(const [0, 1, 2]);
      expect(collectingOf(useCase).problem, 'Pick at most 2');

      useCase.submitChoices(const [0, 7]);
      expect(collectingOf(useCase).problem, 'Pick from the listed options');

      useCase.submitChoices(const [1, 0]);
      await settle();
      expect(received!.get(files), ['a', 'b']);
      await useCase.dispose();
    });

    test('submissions no-op on mismatched params', () async {
      const name = ParamKey<String>('name');
      const pick = ParamKey<String>('pick');
      final text = simpleCommand(
        'a.text',
        next: (soFar) => soFar.maybe(name) == null
            ? const TextParam(key: name, label: 'Name')
            : null,
      );
      final choice = simpleCommand(
        'a.choice',
        next: (soFar) => soFar.maybe(pick) == null
            ? ChoiceParam<String>.fixed(
                key: pick,
                label: 'Pick',
                options: const [Option(value: 'x', label: 'X')],
              )
            : null,
      );
      final useCase = sessionOf([text, choice])
        ..activate(text)
        ..submitChoice(const Option(value: 'x', label: 'X'))
        ..submitChoices(const [0])
        ..confirm();
      expect(collectingOf(useCase).param, isA<TextParam>());
      expect(collectingOf(useCase).problem, isNull);

      useCase
        ..back()
        ..activate(choice)
        ..submitText('hello');
      expect(collectingOf(useCase).param, isA<ChoiceParam<String>>());
      await useCase.dispose();
    });

    test('ending mid-collection cancels the option watcher', () async {
      const pick = ParamKey<String>('pick');
      final options = StreamController<List<Option<String>>>.broadcast();
      addTearDown(options.close);
      final command = simpleCommand(
        'a.choice',
        next: (soFar) => soFar.maybe(pick) == null
            ? ChoiceParam<String>(
                key: pick,
                label: 'Pick',
                options: options.stream,
              )
            : null,
      );
      final useCase = sessionOf([command])..activate(command);
      expect(options.hasListener, isTrue);

      useCase.end();
      expect(useCase.session, isA<CommandSessionClosed>());
      expect(options.hasListener, isFalse);

      useCase.open();
      expect(useCase.session, isA<CommandSessionBrowsing>());
      await useCase.dispose();
    });

    test('ending while invoking drops the result', () async {
      final finish = Completer<CommandResult>();
      final slow = simpleCommand('a.slow', invoke: (_) => finish.future);
      final useCase = sessionOf([slow])
        ..activate(slow)
        ..end();
      finish.complete(const CommandRejected('late'));
      await settle();
      expect(useCase.session, isA<CommandSessionClosed>());

      useCase.open();
      expect(browsingOf(useCase).error, isNull);
      await useCase.dispose();
    });

    test('backing into a flow that dried up invokes', () async {
      const first = ParamKey<String>('first');
      var extraStep = true;
      var invoked = false;
      final command = simpleCommand(
        'a.impure',
        next: (soFar) {
          if (!extraStep) return null;
          return soFar.maybe(first) == null
              ? ChoiceParam<String>.fixed(
                  key: first,
                  label: 'First',
                  options: const [Option(value: 'x', label: 'X')],
                )
              : ChoiceParam<String>.fixed(
                  key: const ParamKey('second'),
                  label: 'Second',
                  options: const [Option(value: 'y', label: 'Y')],
                );
        },
        invoke: (_) async {
          invoked = true;
          return const CommandRan();
        },
      );
      final useCase = sessionOf([command])..activate(command);
      await settle();
      useCase.submitChoice(collectingOf(useCase).options.single);
      await settle();
      expect(collectingOf(useCase).param.label, 'Second');

      extraStep = false;
      useCase.back();
      await settle();
      expect(invoked, isTrue);
      await useCase.dispose();
    });
  });
}
