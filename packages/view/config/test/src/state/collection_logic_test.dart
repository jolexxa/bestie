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
      toolCount: 0,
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
    logic
      ..input(enter)
      ..input(enter);
    expect(logic.value, isA<CollectionRosterState>());
    verify(() => editor.deleteEntry('Draft')).called(2);
  });
}
