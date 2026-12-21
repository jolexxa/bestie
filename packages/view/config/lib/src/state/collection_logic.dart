import 'dart:async';
import 'dart:convert';

import 'package:bestie_config_view/src/state/config_cubit.dart';
import 'package:bestie_config_view/src/state/config_input.dart';
import 'package:bestie_config_view/src/state/config_output.dart';
import 'package:config_use_case/config_use_case.dart';
import 'package:intentions/intentions.dart';
import 'package:logic_blocks/logic_blocks.dart';

@PartOf(ConfigCubit)
final class CollectionLogic extends LogicBlock<CollectionState> {
  CollectionLogic({
    required ConfigCollectionSection section,
    required ConfigCollectionEditor editor,
    required ConfigUseCase config,
  }) {
    set(editor);
    set(config);
    set(CollectionData(section, editor.roster));
    set(CollectionRosterState());
    set(CollectionPresetState());
    set(CollectionDetailsState());
    set(CollectionEditingState());
    set(CollectionValuesState());
    set(CollectionValueActionsState());
    set(CollectionValueEditState());
    set(CollectionDiscardState());
    set(CollectionDeleteState());
    set(CollectionReviewState());
  }

  StreamSubscription<ConfigCollectionRoster>? _subscription;

  @override
  Transition getInitialState() => to<CollectionRosterState>();

  @override
  void onStart() {
    _subscription = get<ConfigCollectionEditor>().rosterStream.listen(
      (roster) => input(_RosterChanged(roster)),
    );
  }

  @override
  void onStop() {
    unawaited(_subscription?.cancel());
    _subscription = null;
  }
}

@model
final class _RosterChanged {
  const _RosterChanged(this.roster);
  final ConfigCollectionRoster roster;
}

@model
final class CollectionActivate {
  const CollectionActivate();
}

@model
final class CollectionCommandRejected {
  const CollectionCommandRejected(this.message);
  final String message;
}

@model
final class CollectionBack {
  const CollectionBack();
}

@model
enum CollectionAction {
  open,
  create,
  preset,
  edit,
  save,
  command,
  delete,
  discard,
  keepEditing,
  confirmDelete,
  remove,
  moveUp,
  moveDown,
}

@model
class CollectionItem {
  const CollectionItem(this.action, this.label, this.description);
  final CollectionAction action;
  final String label;
  final String description;
}

@model
final class CollectionField extends CollectionItem {
  CollectionField(this.key, {this.address})
    : super(CollectionAction.edit, key.field.label, key.field.description);
  final ConfigKeyBase key;
  final ConfigAddressBase? address;
}

@model
final class CollectionData {
  CollectionData(this.section, this.roster);
  final ConfigCollectionSection section;
  ConfigCollectionRoster roster;
  int selectedIndex = 0;
  int rosterIndex = 0;
  int detailIndex = 0;
  int valueIndex = 0;
  ConfigKeyBase get valueKey => (details[detailIndex] as CollectionField).key;
  List<String> get values => switch (draft!.value(valueKey)) {
    final ConfigMap map => [
      for (final entry in map.entries) '${entry.key}=${entry.value}',
    ],
    final List<String> list => List.of(list),
    _ => <String>[],
  };
  String? selectedId;
  ConfigCreationPreset? preset;
  ConfigEntryDraft? original;
  ConfigEntryDraft? draft;
  String? editError;
  String? actionError;
  ChangePage? pendingPage;
  bool pendingCommand = false;

  ConfigCollectionEntry? get entry =>
      selectedId == null ? null : roster.entry(selectedId!);
  bool get dirty => draft != null && !draft!.hasSameValues(original!);

  List<CollectionItem> get details => [
    if (draft != null) ...[
      for (final key in section.activeFields(draft!)) CollectionField(key),
      if (selectedId == null || dirty)
        CollectionItem(
          CollectionAction.save,
          'Save ${section.entryLabel}',
          'Validate and save changes',
        ),
    ] else
      for (final address
          in section.fixedFields[selectedId] ?? const <ConfigAddressBase>[])
        CollectionField(address.key, address: address),
    if (entry?.command case final command?)
      CollectionItem(
        CollectionAction.command,
        command.label,
        command.description,
      ),
    if (entry?.editable ?? false)
      CollectionItem(
        CollectionAction.delete,
        'Delete ${section.entryLabel}',
        'Ask before removing this ${section.entryLabel}',
      ),
  ];

  void reset() {
    selectedIndex = rosterIndex.clamp(0, roster.entries.length);
    selectedId = null;
    preset = null;
    original = draft = null;
    actionError = editError = null;
    pendingPage = null;
    pendingCommand = false;
  }
}

@model
sealed class CollectionState extends StateLogic<CollectionState> {
  CollectionState() {
    on<_RosterChanged>((event) {
      final previous = data.roster;
      if (previous == event.roster) return toSelf();
      final wasRoster = this is CollectionRosterState;
      final id = wasRoster
          ? previous.entries.elementAtOrNull(data.selectedIndex)?.id
          : data.selectedId;
      data.roster = event.roster;
      final index = data.roster.entries.indexWhere((e) => e.id == id);
      if (wasRoster) {
        data.selectedIndex = id == null
            ? data.roster.entries.length
            : index < 0
            ? data.selectedIndex.clamp(0, data.roster.entries.length)
            : index;
        output(CursorMoved(data.selectedIndex));
      } else if (id != null) {
        if (index < 0) return _roster();
        data.rosterIndex = index;
      }
      return _updated();
    });
    on<CollectionCommandRejected>((event) {
      data.actionError = event.message;
      return _updated();
    });
    on<MoveSelection>((event) => _select(data.selectedIndex + event.delta));
    on<SelectRow>((event) => _select(event.index));
    on<ChangePage>((event) {
      if (this is CollectionReviewState ||
          this is CollectionDeleteState ||
          this is CollectionDiscardState) {
        return toSelf();
      }
      if (this is CollectionRosterState) {
        output(event);
        return toSelf();
      }
      if (this is CollectionValuesBase) {
        data.selectedIndex = data.detailIndex;
      }
      return _leave(page: event);
    });
  }

  CollectionData get data => get<CollectionData>();
  ConfigCollectionEditor get editor => get<ConfigCollectionEditor>();
  ConfigUseCase get config => get<ConfigUseCase>();
  ConfigCollectionSection get section => data.section;
  bool get editing =>
      this is CollectionEditingState || this is CollectionValueEditState;
  List<CollectionItem> get rows;
  CollectionItem get selected => rows[data.selectedIndex];
  String get heading =>
      '‹ ${data.entry?.displayName ?? data.preset?.label ?? section.addLabel}';

  Transition _select(int index) {
    if (editing) return toSelf();
    data.selectedIndex = index.clamp(0, rows.length - 1);
    output(CursorMoved(data.selectedIndex));
    return _updated();
  }

  Transition _updated() {
    output(const ConfigStateUpdated());
    return toSelf();
  }

  Transition _roster() {
    data.reset();
    return to<CollectionRosterState>();
  }

  Transition _create(ConfigCreationPreset? preset) {
    data.preset = preset;
    data.original = data.draft = editor.createDraft(presetId: preset?.id);
    final initial = section.fields.indexWhere(
      (k) => k.id == preset?.initialField?.id,
    );
    data.selectedIndex = initial < 0 ? 0 : initial;
    return to<CollectionDetailsState>();
  }

  Transition _leave({ChangePage? page, bool command = false}) {
    data.pendingPage = page;
    data.pendingCommand = command;
    if (data.dirty) {
      data.detailIndex = data.selectedIndex;
      data.selectedIndex = 0;
      return to<CollectionDiscardState>();
    }
    return _finish();
  }

  Transition _finish() {
    final page = data.pendingPage;
    final command = data.pendingCommand;
    data.pendingPage = null;
    data.pendingCommand = false;
    if (page != null) output(page);
    if (command) {
      if (data.entry?.command case final action?) {
        output(ConfigCommandRequested(action.request));
      }
      data.selectedIndex = data.details.indexWhere(
        (item) => item.action == CollectionAction.command,
      );
      return to<CollectionDetailsState>();
    }
    return _roster();
  }

  Transition _save() {
    if (section.review?.call(data.draft!) != null) {
      if (this is CollectionDetailsState) data.detailIndex = data.selectedIndex;
      data.selectedIndex = 0;
      return to<CollectionReviewState>();
    }
    return _commit();
  }

  Transition _commit() {
    switch (editor.saveDraft(section.forSave(data.draft!))) {
      case ConfigEntrySaved(:final id):
        final index = data.roster.entries.indexWhere((entry) => entry.id == id);
        data.original = data.draft;
        if (index >= 0) data.rosterIndex = index;
        return _finish();
      case ConfigEntryMissing():
        return _roster();
      case ConfigEntryInvalid(:final message) ||
          ConfigEntryWriteFailed(:final message):
        data.actionError = message;
        data.selectedIndex = data.details.indexWhere(
          (item) => item.action == CollectionAction.save,
        );
        output(const ConfigStateUpdated());
        return to<CollectionDetailsState>();
    }
  }
}

@model
final class CollectionRosterState extends CollectionState {
  CollectionRosterState() {
    on<RequestClose>((_) {
      output(const CollectionBack());
      return toSelf();
    });
    on<CollectionActivate>((_) {
      data.rosterIndex = data.selectedIndex;
      data.actionError = null;
      final entry = data.roster.entries.elementAtOrNull(data.selectedIndex);
      if (entry == null) {
        if (section.presets.isEmpty) return _create(null);
        data.selectedIndex = 0;
        return to<CollectionPresetState>();
      }
      if (!entry.editable && !section.fixedFields.containsKey(entry.id)) {
        if (entry.command case final action?) {
          output(ConfigCommandRequested(action.request));
        }
        return toSelf();
      }
      if (entry.editable) {
        final draft = editor.loadDraft(entry.id);
        if (draft == null) {
          data.actionError =
              'This ${section.entryLabel} is no longer available.';
          return _updated();
        }
        data.original = data.draft = draft;
      }
      data.selectedId = entry.id;
      data.selectedIndex = 0;
      return to<CollectionDetailsState>();
    });
  }

  @override
  String get heading => section.heading;

  @override
  List<CollectionItem> get rows => [
    for (final entry in data.roster.entries)
      CollectionItem(CollectionAction.open, entry.displayName, entry.subtitle),
    CollectionItem(
      CollectionAction.create,
      '+ ${section.addLabel}',
      section.addDescription,
    ),
  ];
}

@model
final class CollectionPresetState extends CollectionState {
  CollectionPresetState() {
    on<CollectionActivate>((_) => _create(section.presets[data.selectedIndex]));
    on<RequestClose>((_) => _roster());
  }

  @override
  String get heading => '‹ ${section.addLabel}';

  @override
  List<CollectionItem> get rows => [
    for (final preset in section.presets)
      CollectionItem(CollectionAction.preset, preset.label, preset.description),
  ];
}

@model
final class CollectionDetailsState extends CollectionState {
  CollectionDetailsState() {
    on<InlineAdjust>((event) => _adjust(event.delta));
    on<RequestClose>((_) => _leave());
    on<CollectionActivate>((_) {
      data.actionError = null;
      switch (selected.action) {
        case CollectionAction.edit:
          final field = (selected as CollectionField).key.field;
          if (field is OrderedTextField || field is KeyValueField) {
            data.detailIndex = data.selectedIndex;
            data.selectedIndex = 0;
            return to<CollectionValuesState>();
          }
          if (!field.customEditable) return _adjust(1);
          return to<CollectionEditingState>();
        case CollectionAction.save:
          return _save();
        case CollectionAction.command:
          return _leave(command: true);
        case CollectionAction.delete:
          data.detailIndex = data.selectedIndex;
          data.selectedIndex = 0;
          return to<CollectionDeleteState>();
        case _:
          return toSelf();
      }
    });
  }

  Transition _adjust(int delta) {
    if (selected case CollectionField(:final key, address: null)) {
      final current = data.draft!.value(key);
      final next = key.field.adjustValue(current, delta);
      if (next != current) data.draft = data.draft!.withValue(key, next);
    }
    return _updated();
  }

  @override
  List<CollectionItem> get rows => data.details;
}

@model
final class CollectionEditingState extends CollectionState {
  CollectionEditingState() {
    onEnter(() {
      final field = selected as CollectionField;
      _address = field.address;
      final address = _address;
      if (address != null) config.beginEditing(address);
      final value = address == null
          ? data.draft!.value(field.key)
          : config.resolveBase(address);
      output(ConfigEditStarted(field.key.field.formatValue(value)));
    });
    onExit(() {
      if (_address != null) config.endEditing();
      _address = null;
      data.editError = null;
    });
    on<ConfirmEdit>((event) {
      final item = selected as CollectionField;
      if (item.address case final address?) {
        if (config.applyText(address, event.text) case ConfigTextRejected(
          :final message,
        )) {
          return _reject(message);
        }
      } else {
        final field = item.key.field;
        final parsed = field.parseValue(event.text);
        if (parsed == null) return _reject('Invalid value');
        if (field.validateValue(parsed) case Invalid(:final message)) {
          return _reject(message);
        }
        data.draft = data.draft!.withValue(item.key, parsed);
      }
      return to<CollectionDetailsState>();
    });
    on<CancelEdit>((_) => to<CollectionDetailsState>());
    on<RequestClose>((_) => to<CollectionDetailsState>());
  }

  ConfigAddressBase? _address;

  Transition _reject(String message) {
    data.editError = message;
    return _updated();
  }

  @override
  List<CollectionItem> get rows => data.details;
}

@model
final class CollectionDiscardState extends CollectionState {
  CollectionDiscardState() {
    on<RequestClose>((_) => _resume());
    on<CollectionActivate>((_) {
      switch (selected.action) {
        case CollectionAction.save:
          return _save();
        case CollectionAction.discard:
          data.draft = data.original;
          return _finish();
        case _:
          return _resume();
      }
    });
  }

  Transition _resume() {
    data.pendingCommand = false;
    data.pendingPage = null;
    data.selectedIndex = data.detailIndex;
    return to<CollectionDetailsState>();
  }

  @override
  String get heading => '‹ Unsaved ${section.entryLabel} changes';

  @override
  List<CollectionItem> get rows => const [
    CollectionItem(
      CollectionAction.save,
      'Save and leave',
      'Validate and save changes',
    ),
    CollectionItem(
      CollectionAction.discard,
      'Discard changes',
      'Abandon this draft',
    ),
    CollectionItem(
      CollectionAction.keepEditing,
      'Keep editing',
      'Return to this draft',
    ),
  ];
}

@model
final class CollectionReviewState extends CollectionState {
  CollectionReviewState() {
    on<RequestClose>((_) {
      data.pendingPage = null;
      data.pendingCommand = false;
      data.selectedIndex = data.detailIndex;
      return to<CollectionDetailsState>();
    });
    on<CollectionActivate>(
      (_) => selected.action == CollectionAction.save
          ? _commit()
          : _select(data.selectedIndex + 1),
    );
  }
  @override
  String get heading => '‹ Review before saving';
  @override
  List<CollectionItem> get rows {
    final review = section.review!(data.draft!)!;
    return [
      for (final chunk in RegExp('.{1,40}', unicode: true).allMatches(review))
        CollectionItem(
          CollectionAction.open,
          chunk.group(0)!,
          'Enter continues · Esc cancels',
        ),
      const CollectionItem(
        CollectionAction.save,
        'Confirm and save',
        'Changes take effect on restart',
      ),
    ];
  }
}

@model
final class CollectionDeleteState extends CollectionState {
  CollectionDeleteState() {
    on<RequestClose>((_) => _resume());
    on<CollectionActivate>((_) {
      if (editor.deleteEntry(data.selectedId!) case ConfigEntryWriteFailed(
        :final message,
      )) {
        data.actionError = message;
        return _resume();
      }
      return _roster();
    });
  }

  Transition _resume() {
    data.pendingCommand = false;
    data.pendingPage = null;
    data.selectedIndex = data.detailIndex;
    return to<CollectionDetailsState>();
  }

  @override
  String get heading => '‹ Confirm deletion';

  @override
  List<CollectionItem> get rows => [
    CollectionItem(
      CollectionAction.confirmDelete,
      'Delete ${data.entry?.displayName}',
      data.roster.deletionWarning(data.selectedId!) ??
          'Enter confirms · Esc cancels',
    ),
  ];
}

@model
sealed class CollectionValuesBase extends CollectionState {
  @override
  String get heading => '‹ ${data.valueKey.field.label}';

  Transition _return() {
    data.selectedIndex = data.valueIndex.clamp(0, data.values.length);
    return to<CollectionValuesState>();
  }

  Transition _apply(List<String> values) {
    Object result = values;
    if (data.valueKey.field case final KeyValueField field) {
      final map = <String, String>{};
      for (final item in values) {
        final split = item.indexOf('=');
        if (split < 1) return _error('Enter KEY=VALUE.');
        final key = item.substring(0, split);
        if (map.containsKey(key)) return _error('Duplicate key.');
        map[key] = item.substring(split + 1);
      }
      if (field.validate(map) case Invalid(:final message)) {
        return _error(message);
      }
      result = map;
    }
    data.draft = data.draft!.withValue(data.valueKey, result);
    return _return();
  }

  Transition _error(String message) {
    data.editError = message;
    return _updated();
  }
}

@model
final class CollectionValuesState extends CollectionValuesBase {
  CollectionValuesState() {
    on<RequestClose>((_) {
      data.selectedIndex = data.detailIndex;
      return to<CollectionDetailsState>();
    });
    on<CollectionActivate>((_) {
      data.valueIndex = data.selectedIndex;
      data.selectedIndex = 0;
      return data.valueIndex == data.values.length
          ? to<CollectionValueEditState>()
          : to<CollectionValueActionsState>();
    });
  }
  @override
  List<CollectionItem> get rows {
    final field = data.valueKey.field;
    final values = data.values;
    return [
      for (var index = 0; index < values.length; index++)
        CollectionItem(
          CollectionAction.open,
          field is KeyValueField && field.maskValues
              ? '${values[index].split('=').first}=••••••••'
              : jsonEncode(values[index]),
          field is KeyValueField
              ? 'Edit or remove'
              : 'Item ${index + 1} · Edit, move or remove',
        ),
      CollectionItem(
        CollectionAction.create,
        field is KeyValueField ? '+ Add entry' : '+ Add item',
        field.description,
      ),
    ];
  }
}

@model
final class CollectionValueActionsState extends CollectionValuesBase {
  CollectionValueActionsState() {
    on<RequestClose>((_) => _return());
    on<CollectionActivate>((_) {
      final action = selected.action;
      if (action == CollectionAction.edit) {
        return to<CollectionValueEditState>();
      }
      final values = data.values;
      final removed = values.removeAt(data.valueIndex);
      if (action != CollectionAction.remove) {
        data.valueIndex += action == CollectionAction.moveUp ? -1 : 1;
        values.insert(data.valueIndex, removed);
      }
      return _apply(values);
    });
  }

  @override
  List<CollectionItem> get rows => [
    const CollectionItem(CollectionAction.edit, 'Edit', 'Change this item'),
    if (data.valueKey.field is OrderedTextField) ...[
      if (data.valueIndex > 0)
        const CollectionItem(
          CollectionAction.moveUp,
          'Move up',
          'Earlier in the list',
        ),
      if (data.valueIndex + 1 < data.values.length)
        const CollectionItem(
          CollectionAction.moveDown,
          'Move down',
          'Later in the list',
        ),
    ],
    const CollectionItem(CollectionAction.remove, 'Remove', 'Remove this item'),
  ];
}

@model
final class CollectionValueEditState extends CollectionValuesBase {
  CollectionValueEditState() {
    onEnter(
      () => output(
        ConfigEditStarted(data.values.elementAtOrNull(data.valueIndex) ?? ''),
      ),
    );
    onExit(() => data.editError = null);
    on<CancelEdit>((_) => _return());
    on<RequestClose>((_) => _return());
    on<ConfirmEdit>((event) {
      final values = data.values;
      if (data.valueIndex == values.length) {
        values.add(event.text);
      } else {
        values[data.valueIndex] = event.text;
      }
      return _apply(values);
    });
  }

  @override
  List<CollectionItem> get rows => [
    CollectionItem(
      CollectionAction.edit,
      data.valueKey.field is KeyValueField ? 'KEY=VALUE' : 'Value',
      '',
    ),
  ];
}
