import 'package:config_protocol/src/config_collection_editor.dart';
import 'package:config_protocol/src/config_key.dart';
import 'package:config_protocol/src/config_map_collection.dart';

/// Declarative description of one config-overlay page.
sealed class ConfigPage {
  const ConfigPage({required this.id, required this.label});

  /// Stable identifier.
  final String id;

  /// User-visible label.
  final String label;
}

/// Page composed of one or more [ConfigSection]s.
final class ConfigParamPage extends ConfigPage {
  const ConfigParamPage({
    required super.id,
    required super.label,
    required this.sections,
  });

  final List<ConfigSection> sections;

  /// Every address on the page, in section order.
  Iterable<ConfigAddressBase> get addresses =>
      sections.expand((section) => section.addresses);
}

/// Page whose content is owned by the feature renderer, keyed by [id].
sealed class ConfigCustomPage extends ConfigPage {
  const ConfigCustomPage({required super.id, required super.label});
}

/// A read-only, informative page: a list of feature-defined rows the user can
/// arrow through.
final class ConfigInfoPage extends ConfigCustomPage {
  const ConfigInfoPage({
    required super.id,
    required super.label,
    required this.rowCount,
    required this.visualIndex,
  });

  /// Number of arrow-navigable rows for a given `entryCount`.
  final int Function(int entryCount) rowCount;

  /// Maps a selected `rowIndex` to its position in the rendered visual
  /// list for scroll-into-view.
  final int Function(int rowIndex, int entryCount) visualIndex;
}

/// A page rendered as a single scrollable document.
final class ConfigDocumentPage extends ConfigCustomPage {
  const ConfigDocumentPage({required super.id, required super.label});
}

/// One section on a [ConfigParamPage]: the settings it shows, in order.
final class ConfigSection {
  const ConfigSection({required this.heading, required this.addresses});

  final String heading;
  final List<ConfigAddressBase> addresses;
}

/// An editable keyed collection alongside ordinary sections on the same page.
final class ConfigCollectionSection extends ConfigSection {
  ConfigCollectionSection({
    required super.heading,
    required this.collection,
    required this.entryLabel,
    required this.addLabel,
    required this.addDescription,
    required Iterable<ConfigKeyBase> fields,
    this.variants,
    this.review,
    this.creationFields = const [],
    Iterable<ConfigCreationPreset> presets = const [],
    Map<String, List<ConfigAddressBase>> fixedFields = const {},
  }) : fields = List.unmodifiable(fields),
       presets = List.unmodifiable(presets),
       fixedFields = Map.unmodifiable({
         for (final entry in fixedFields.entries)
           entry.key: List<ConfigAddressBase>.unmodifiable(entry.value),
       }),
       super(addresses: const []);

  final ConfigMapCollection collection;
  String get id => collection.key.id;
  final String entryLabel;
  final String addLabel;
  final String addDescription;
  final List<ConfigKeyBase> fields;
  final List<ConfigCreationPreset> presets;
  final ConfigVariants<Object?>? variants;
  final List<ConfigKeyBase> creationFields;
  final String? Function(ConfigEntryDraft draft)? review;

  List<ConfigKeyBase> activeFields(ConfigEntryDraft draft) => [
    if (draft.id == null) ...creationFields,
    ...fields,
    if (variants case final group?) ...group.selected(draft),
  ];

  ConfigEntryDraft forSave(ConfigEntryDraft draft) =>
      variants == null ? draft : draft.only(activeFields(draft));

  /// Ordinary settings for built-in rows that have no stored collection entry.
  final Map<String, List<ConfigAddressBase>> fixedFields;

  Iterable<ConfigAddressBase> fieldsAt(String id) =>
      fields.map((key) => key.atScope(collection.scopeOf(id)));
}

/// Selecting a preset proposes a draft without allocating a stored entry.
final class ConfigCreationPreset {
  const ConfigCreationPreset({
    required this.id,
    required this.label,
    required this.description,
    this.initialField,
  });

  final String id;
  final String label;
  final String description;
  final ConfigKeyBase? initialField;
}

/// The full data-driven description of the app's config overlay.
final class ConfigLayout {
  const ConfigLayout({required this.pages, required this.initialPageId});

  /// Ordered list of pages (cycle order in the overlay).
  final List<ConfigPage> pages;

  /// Id of the page selected when the overlay first opens. Must match
  /// one of [pages]; consumers clamp to this when an unknown id is
  /// encountered.
  final String initialPageId;

  /// Lookup by id; returns `null` if no such page.
  ConfigPage? pageById(String id) =>
      pages.where((page) => page.id == id).firstOrNull;
}

/// The selector is one of the shared fields, with separate keys per variant.
final class ConfigVariants<T> {
  ConfigVariants(this.selector, Map<T, List<ConfigKeyBase>> groups)
    : groups = Map.unmodifiable({
        for (final entry in groups.entries)
          entry.key: List<ConfigKeyBase>.unmodifiable(entry.value),
      });
  final ConfigKey<T> selector;
  final Map<T, List<ConfigKeyBase>> groups;
  List<ConfigKeyBase> selected(ConfigEntryDraft draft) =>
      groups[draft.read(selector)] ?? const [];
}
