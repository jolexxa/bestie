import 'dart:async';

import 'package:bestie_config_view/bestie_config_view.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

import '../config_stub.dart';

class _Editor extends Mock implements ConfigCollectionEditor {}

class _Roster extends Mock implements ConfigCollectionRoster {}

class _Entry extends Mock implements ConfigCollectionEntry {}

ConfigCollectionRoster _roster(List<String> ids) {
  final roster = _Roster();
  final entries = <ConfigCollectionEntry>[];
  for (final id in ids) {
    final entry = _Entry();
    when(() => entry.id).thenReturn(id);
    when(() => entry.displayName).thenReturn(id);
    when(() => entry.subtitle).thenReturn('Note');
    when(() => entry.editable).thenReturn(true);
    when(() => roster.entry(id)).thenReturn(entry);
    entries.add(entry);
  }
  when(() => roster.entries).thenReturn(entries);
  return roster;
}

void main() {
  final title = ConfigKey<String>(
    id: 'title',
    path: const ['title'],
    codec: ConfigCodecs.strings,
    defaultValue: () => '',
    field: const OpaqueField(label: 'Title', description: 'Note title'),
  );
  final section = ConfigCollectionSection(
    heading: 'Notes',
    collection: ConfigMapCollection(id: 'notes', path: const ['notes']),
    entryLabel: 'note',
    addLabel: 'New note',
    addDescription: 'Add a note',
    fields: [title],
  );
  late _Editor editor;
  late StreamController<ConfigCollectionRoster> updates;
  late CollectionLogic logic;
  const enter = CollectionActivate();
  const back = RequestClose();
  const down = MoveSelection(1);
  setUpAll(() => registerFallbackValue(ConfigEntryDraft()));
  setUp(() {
    editor = _Editor();
    updates = StreamController<ConfigCollectionRoster>.broadcast(sync: true);
    final initial = _roster(['Draft']);
    when(() => editor.roster).thenReturn(initial);
    when(() => editor.rosterStream).thenAnswer((_) => updates.stream);
    when(() => editor.createDraft()).thenAnswer((_) => ConfigEntryDraft());
    when(() => editor.loadDraft('Draft')).thenAnswer(
      (_) => ConfigEntryDraft(id: 'Draft', values: {title: 'Draft'}),
    );
    logic = CollectionLogic(
      section: section,
      editor: editor,
      config: MockConfigUseCase(),
    )..start();
    addTearDown(() async {
      logic.stop();
      expect(updates.hasListener, isFalse);
      await updates.close();
    });
  });

  test('roster refresh keeps Add selected and clamps a removed selection', () {
    logic.input(down);
    updates.add(_roster(['Draft', 'New']));
    expect(logic.value.selected.action, CollectionAction.create);
    logic.input(const MoveSelection(-1));
    updates.add(_roster([]));
    expect(logic.value.selected.action, CollectionAction.create);
  });

  test('a scalar draft rejects malformed input without changing its value', () {
    final size = ConfigKey<double>(
      id: 'size',
      path: const ['size'],
      codec: ConfigCodecs.doubles,
      defaultValue: () => 1,
      field: const NumericField<double>(
        label: 'Size',
        description: '',
        min: 0,
        max: 10,
        step: 0.5,
      ),
    );
    final form = CollectionLogic(
      section: ConfigCollectionSection(
        heading: 'Notes',
        collection: section.collection,
        entryLabel: 'note',
        addLabel: 'Add',
        addDescription: '',
        fields: [size],
      ),
      editor: editor,
      config: MockConfigUseCase(),
    )..start();
    addTearDown(form.stop);
    form
      ..input(down)
      ..input(enter)
      ..input(enter)
      ..input(const ConfirmEdit('not numeric'));
    expect(form.value.editing, isTrue);
    expect(form.value.data.editError, 'Invalid value');
    expect(form.value.data.draft!.read(size), 1);
    expect(form.value.data.values, isEmpty);
    form.input(const ConfirmEdit('2.5'));
    expect(form.value.data.draft!.read(size), 2.5);
  });

  test('an entry removed just before opening stays on the roster', () {
    when(() => editor.loadDraft('Draft')).thenReturn(null);
    logic.input(enter);
    expect(logic.value, isA<CollectionRosterState>());
    expect(logic.value.data.actionError, contains('no longer available'));
  });

  test('saving an entry removed elsewhere returns to the roster', () {
    when(() => editor.saveDraft(any())).thenReturn(const ConfigEntryMissing());
    logic
      ..input(enter)
      ..input(enter)
      ..input(const ConfirmEdit('Review'))
      ..input(down)
      ..input(enter);
    expect(logic.value, isA<CollectionRosterState>());
    verify(() => editor.saveDraft(any())).called(1);
  });

  test('backing out of a page change keeps the unsaved value', () {
    logic
      ..input(enter)
      ..input(enter)
      ..input(const ConfirmEdit('Review'))
      ..input(const ChangePage(1));
    expect(logic.value, isA<CollectionDiscardState>());
    logic
      ..input(const ChangePage(1))
      ..input(back);
    expect(logic.value, isA<CollectionDetailsState>());
    expect(logic.value.data.draft!.read(title), 'Review');
    expect(logic.value.data.pendingPage, isNull);
    logic
      ..input(const ChangePage(1))
      ..input(const MoveSelection(2))
      ..input(enter);
    expect(logic.value, isA<CollectionDetailsState>());
    expect(logic.value.data.draft!.read(title), 'Review');
    expect(logic.value.data.pendingPage, isNull);
    verifyNever(() => editor.saveDraft(any()));
  });

  test('review requires confirmation before saving and can be cancelled', () {
    final form = CollectionLogic(
      section: ConfigCollectionSection(
        heading: 'Notes',
        collection: section.collection,
        entryLabel: 'note',
        addLabel: 'Add',
        addDescription: '',
        fields: [title],
        review: (draft) => draft.read(title),
      ),
      editor: editor,
      config: MockConfigUseCase(),
    )..start();
    addTearDown(form.stop);
    when(
      () => editor.saveDraft(any()),
    ).thenReturn(const ConfigEntrySaved('Draft'));
    final text = ' a  ' * 30;
    form
      ..input(enter)
      ..input(enter)
      ..input(ConfirmEdit(text))
      ..input(down)
      ..input(enter);
    expect(form.value, isA<CollectionReviewState>());
    expect(form.value.heading, contains('Review'));
    form.input(enter);
    expect(form.value.data.selectedIndex, 1);
    expect(form.value.rows.take(3).map((item) => item.label).join(), text);
    form
      ..input(back)
      ..input(enter);
    verifyNever(() => editor.saveDraft(any()));
    form
      ..input(const MoveSelection(99))
      ..input(enter);
    verify(() => editor.saveDraft(any())).called(1);
  });

  test('a second collection shares a page with ordinary settings', () async {
    final config = MockConfigUseCase();
    when(() => config.changes).thenAnswer((_) => const Stream.empty());
    final cubit = ConfigCubit(
      configUseCase: config,
      layout: ConfigLayout(
        initialPageId: 'mixed',
        pages: [
          ConfigParamPage(
            id: 'mixed',
            label: 'Mixed',
            sections: [
              ConfigSection(heading: 'General', addresses: [title.global]),
              section,
              accounts,
            ],
          ),
        ],
      ),
      editors: {section.id: editor, accounts.id: mockProviders()},
      availableTools: toolUpdates(),
    );
    try {
      expect(cubit.state.selectedAddress, title.global);
      cubit
        ..moveSelection(1)
        ..activateCollection();
      expect(cubit.collectionState?.heading, 'Notes');
      cubit
        ..activateCollection()
        ..activateCollection()
        ..confirmEdit('Changed');
      expect(cubit.collectionState?.data.draft?.read(title), 'Changed');
      cubit
        ..requestClose()
        ..moveSelection(1)
        ..activateCollection()
        ..requestClose();
      expect(cubit.state.selectedCollection, section);
      cubit
        ..moveSelection(1)
        ..activateCollection();
      expect(cubit.collectionState?.heading, 'Providers');
      expect(cubit.collectionState?.data.draft, isNull);
      verifyNever(() => editor.saveDraft(any()));
    } finally {
      await cubit.close();
    }
  });

  test(
    'transport edits preserve ordered values and save only the active group',
    () {
      final mode = ConfigKey<String>(
        id: 'mode',
        path: const ['mode'],
        codec: ConfigCodecs.strings,
        defaultValue: () => 'local',
        field: EnumField(
          label: 'Transport',
          description: '',
          options: () => ['local', 'remote'],
          optionLabel: (s) => s,
        ),
      );
      final arguments = ConfigKey<List<String>>(
        id: 'args',
        path: const ['args'],
        codec: ConfigCodecs.stringLists,
        defaultValue: () => [],
        field: const OrderedTextField(label: 'Arguments', description: ''),
      );
      final headers = ConfigKey<ConfigMap>(
        id: 'headers',
        path: const ['headers'],
        codec: ConfigCodecs.maps,
        defaultValue: () => {},
        field: const KeyValueField(
          label: 'Headers',
          description: '',
          caseSensitive: false,
        ),
      );
      final schema = ConfigCollectionSection(
        heading: 'Servers',
        collection: section.collection,
        entryLabel: 'server',
        addLabel: 'New',
        addDescription: '',
        fields: [mode],
        variants: ConfigVariants(mode, {
          'local': [arguments],
          'remote': [headers],
        }),
      );
      final form = CollectionLogic(
        section: schema,
        editor: editor,
        config: MockConfigUseCase(),
      )..start();
      addTearDown(form.stop);
      form
        ..input(down)
        ..input(enter)
        ..input(down)
        ..input(enter);
      for (final value in [' a ', '', ' a ']) {
        form
          ..input(const MoveSelection(99))
          ..input(enter)
          ..input(ConfirmEdit(value));
      }
      expect(form.value.data.draft!.read(arguments), [' a ', '', ' a ']);
      form
        ..input(enter)
        ..input(enter);
      expect(form.value.heading, contains('Arguments'));
      expect(form.value.rows.single.label, 'Value');
      form.input(const ConfirmEdit('replacement'));
      expect(form.value.data.draft!.read(arguments), [
        ' a ',
        '',
        'replacement',
      ]);
      form
        ..input(enter)
        ..input(enter)
        ..input(const ConfirmEdit(' a '))
        ..input(enter)
        ..input(down)
        ..input(enter);
      expect(form.value.data.draft!.read(arguments), [' a ', ' a ', '']);
      form
        ..input(enter)
        ..input(const MoveSelection(99))
        ..input(enter)
        ..input(back);
      expect(form.value.data.draft!.read(arguments), [' a ', '']);
      form
        ..input(const MoveSelection(-1))
        ..input(enter)
        ..input(down)
        ..input(enter)
        ..input(enter)
        ..input(const ConfirmEdit('Key=value=x'));
      expect(form.value.selected.label, isNot(contains('value=x')));
      form.input(const ChangePage(1));
      expect(form.value, isA<CollectionDiscardState>());
      form.input(back);
      expect(form.value.selected.label, 'Headers');
      form
        ..input(enter)
        ..input(down)
        ..input(enter)
        ..input(const ConfirmEdit('KEY=duplicate'));
      expect(form.value.data.editError, contains('Duplicate'));
      form
        ..input(back)
        ..input(back)
        ..input(const MoveSelection(-1))
        ..input(enter);
      expect(form.value.data.draft!.read(arguments), [' a ', '']);
      expect(schema.forSave(form.value.data.draft!).read(headers), isEmpty);
      form.input(enter);
      final active = schema.forSave(form.value.data.draft!);
      expect(active.read(headers), {'Key': 'value=x'});
      expect(active.read(arguments), isEmpty);
    },
  );

  test('creation without presets restores focus when cancelled', () {
    logic
      ..input(down)
      ..input(enter)
      ..input(back);
    expect(logic.value, isA<CollectionRosterState>());
    expect(logic.value.selected.action, CollectionAction.create);
    verifyNever(() => editor.saveDraft(any()));
  });
  test('failed save keeps the draft and retries the requested page change', () {
    final pages = <int>[];
    final binding = logic.bind()
      ..onOutput<ChangePage>((event) => pages.add(event.delta));
    addTearDown(binding.dispose);
    when(
      () => editor.saveDraft(any()),
    ).thenReturn(const ConfigEntryWriteFailed('Write failed'));
    logic
      ..input(enter)
      ..input(enter)
      ..input(const ConfirmEdit('Review'))
      ..input(const ChangePage(-2))
      ..input(enter);
    expect(logic.value.data.draft?.read(title), 'Review');
    expect(logic.value.data.actionError, 'Write failed');
    expect(pages, isEmpty);
    when(
      () => editor.saveDraft(any()),
    ).thenReturn(const ConfigEntrySaved('Draft'));
    logic.input(enter);
    expect(pages, [-2]);
    expect(logic.value, isA<CollectionRosterState>());
  });
  test(
    'selection follows identity, preserves a draft and exits on removal',
    () {
      updates.add(_roster(['New', 'Draft']));
      expect(logic.value.selected.label, 'Draft');
      logic
        ..input(enter)
        ..input(enter)
        ..input(const ConfirmEdit('Review'))
        ..input(enter);
      updates.add(_roster(['Draft', 'New']));
      expect(logic.value.editing, isTrue);
      expect(logic.value.data.draft?.read(title), 'Review');
      updates.add(_roster(['New']));
      expect(logic.value, isA<CollectionRosterState>());
      expect(logic.value.data.draft, isNull);
      verifyNever(() => editor.saveDraft(any()));
    },
  );
  test('failed delete leaves focus on the same action for retry', () {
    when(
      () => editor.deleteEntry('Draft'),
    ).thenReturn(const ConfigEntryWriteFailed('Write failed'));
    logic
      ..input(enter)
      ..input(down)
      ..input(enter)
      ..input(enter);
    expect(logic.value.data.actionError, 'Write failed');
    expect(logic.value.selected.action, CollectionAction.delete);
    when(
      () => editor.deleteEntry('Draft'),
    ).thenReturn(const ConfigEntryDeleted());
    logic.input(enter);
    expect(logic.value.heading, contains('Confirm deletion'));
    logic.input(enter);
    expect(logic.value, isA<CollectionRosterState>());
    verify(() => editor.deleteEntry('Draft')).called(2);
  });
}
