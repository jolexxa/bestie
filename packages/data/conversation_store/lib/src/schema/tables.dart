import 'package:intentions/intentions.dart' show model;
import 'package:raindrop/raindrop.dart';
import 'package:raindrop_sqlite/raindrop_sqlite.dart';

@model
final class RevisionRow {
  const RevisionRow({
    required this.id,
    required this.version,
    required this.parent,
    required this.source,
    required this.digest,
  });
  final String id;
  final int version;
  final String? parent;
  final String? source;
  final String digest;
}

@model
final class RevisionSchema extends Schema<RevisionRow> {
  RevisionSchema(super.$)
    : id = $.text('id', (row) => row.id).primaryKey(),
      version = $.integer('version', (row) => row.version),
      parent = $
          .text('parent', (row) => row.parent)
          .references(() => revisions.id),
      source = $
          .text('source', (row) => row.source)
          .references(() => revisions.id),
      digest = $.text('digest', (row) => row.digest);
  final ColumnType<String> id;
  final ColumnType<int> version;
  final ColumnType<String?> parent;
  final ColumnType<String?> source;
  final ColumnType<String> digest;
  @override
  RevisionRow fromRow(RowReader read) => RevisionRow(
    id: read(id),
    version: read(version),
    parent: read(parent),
    source: read(source),
    digest: read(digest),
  );
}

final RevisionSchema revisions = sqliteTable('revisions', RevisionSchema.new, (
  t,
) {
  uniqueIndex('revision_version').on(t.version);
  check('version_range', t.version.greaterThanOrEqual(0)).on(t);
  check('root_version', raw('(parent IS NULL) = (version = 0)')).on(t);
});

@model
final class OperationRow {
  const OperationRow({
    required this.id,
    required this.agent,
    required this.body,
  });
  final String id;
  final String agent;
  final String body;
}

@model
final class OperationSchema extends Schema<OperationRow> {
  OperationSchema(super.$)
    : id = $.text('id', (row) => row.id).primaryKey(),
      agent = $.text('agent', (row) => row.agent),
      body = $.text('body', (row) => row.body);
  final ColumnType<String> id;
  final ColumnType<String> agent;
  final ColumnType<String> body;
  @override
  OperationRow fromRow(RowReader read) => OperationRow(
    id: read(id),
    agent: read(agent),
    body: read(body),
  );
}

final OperationSchema operations = sqliteTable(
  'operations',
  OperationSchema.new,
  (t) {
    check('valid_operation', raw('json_valid(body)')).on(t);
  },
);

@model
final class ChangeRow {
  const ChangeRow({
    required this.revision,
    required this.ordinal,
    required this.operation,
  });
  final String revision;
  final int ordinal;
  final String operation;
}

@model
final class ChangeSchema extends Schema<ChangeRow> {
  ChangeSchema(super.$)
    : revision = $
          .text('revision', (row) => row.revision)
          .references(() => revisions.id),
      ordinal = $.integer('ordinal', (row) => row.ordinal),
      operation = $
          .text('operation', (row) => row.operation)
          .references(() => operations.id);
  final ColumnType<String> revision;
  final ColumnType<int> ordinal;
  final ColumnType<String> operation;
  @override
  ChangeRow fromRow(RowReader read) => ChangeRow(
    revision: read(revision),
    ordinal: read(ordinal),
    operation: read(operation),
  );
}

final ChangeSchema changes = sqliteTable('changes', ChangeSchema.new, (t) {
  uniqueIndex('change_order').on(t.revision, t.ordinal);
  uniqueIndex('change_once').on(t.revision, t.operation);
  check('change_ordinal', t.ordinal.greaterThanOrEqual(0)).on(t);
});

@model
final class EntryRow {
  const EntryRow({
    required this.agent,
    required this.id,
    required this.parent,
    required this.evidence,
    required this.body,
  });
  final String agent;
  final String id;
  final String? parent;
  final String? evidence;
  final String body;
}

@model
final class EntrySchema extends Schema<EntryRow> {
  EntrySchema(super.$)
    : agent = $.text('agent', (row) => row.agent),
      id = $.text('id', (row) => row.id).primaryKey(),
      parent = $.text('parent', (row) => row.parent),
      evidence = $
          .text('evidence', (row) => row.evidence)
          .references(() => operations.id),
      body = $.text('body', (row) => row.body);
  final ColumnType<String> agent;
  final ColumnType<String> id;
  final ColumnType<String?> parent;
  final ColumnType<String?> evidence;
  final ColumnType<String> body;
  @override
  EntryRow fromRow(RowReader read) => EntryRow(
    agent: read(agent),
    id: read(id),
    parent: read(parent),
    evidence: read(evidence),
    body: read(body),
  );
}

final EntrySchema entries = sqliteTable('entries', EntrySchema.new, (t) {
  uniqueIndex('agent_entry').on(t.agent, t.id);
  index('children').on(t.agent, t.parent);
  check('valid_entry', raw('json_valid(body)')).on(t);
});

@model
final class PlacementRow {
  const PlacementRow({
    required this.operation,
    required this.ordinal,
    required this.entry,
  });
  final String operation;
  final int ordinal;
  final String entry;
}

@model
final class PlacementSchema extends Schema<PlacementRow> {
  PlacementSchema(super.$)
    : operation = $
          .text('operation', (row) => row.operation)
          .references(() => operations.id),
      ordinal = $.integer('ordinal', (row) => row.ordinal),
      entry = $.text('entry', (row) => row.entry).references(() => entries.id);
  final ColumnType<String> operation;
  final ColumnType<int> ordinal;
  final ColumnType<String> entry;
  @override
  PlacementRow fromRow(RowReader read) => PlacementRow(
    operation: read(operation),
    ordinal: read(ordinal),
    entry: read(entry),
  );
}

final PlacementSchema placements = sqliteTable(
  'placements',
  PlacementSchema.new,
  (t) {
    uniqueIndex('placement_order').on(t.operation, t.ordinal);
    uniqueIndex('placement_once').on(t.operation, t.entry);
    check('placement_ordinal', t.ordinal.greaterThanOrEqual(0)).on(t);
  },
);

@model
final class SessionRow {
  const SessionRow({
    required this.singleton,
    required this.id,
    required this.directory,
    required this.primaryAgent,
    required this.created,
    required this.updated,
    required this.selected,
    required this.draftId,
    required this.draftAdmission,
  });
  final int singleton;
  final String id;
  final String directory;
  final String primaryAgent;
  final int created;
  final int updated;
  final String selected;
  final String? draftId;
  final String? draftAdmission;
}

@model
final class SessionSchema extends Schema<SessionRow> {
  SessionSchema(super.$)
    : singleton = $
          .integer('singleton', (row) => row.singleton)
          .primaryKey(autoIncrement: false),
      id = $.text('id', (row) => row.id),
      directory = $.text('directory', (row) => row.directory),
      primaryAgent = $.text('primary_agent', (row) => row.primaryAgent),
      created = $.integer('created', (row) => row.created),
      updated = $.integer('updated', (row) => row.updated),
      selected = $
          .text('selected', (row) => row.selected)
          .references(() => revisions.id),
      draftId = $.text('draft_id', (row) => row.draftId),
      draftAdmission = $
          .text('draft_admission', (row) => row.draftAdmission)
          .references(() => operations.id);
  final ColumnType<int> singleton;
  final ColumnType<String> id;
  final ColumnType<String> directory;
  final ColumnType<String> primaryAgent;
  final ColumnType<int> created;
  final ColumnType<int> updated;
  final ColumnType<String> selected;
  final ColumnType<String?> draftId;
  final ColumnType<String?> draftAdmission;
  @override
  SessionRow fromRow(RowReader read) => SessionRow(
    singleton: read(singleton),
    id: read(id),
    directory: read(directory),
    primaryAgent: read(primaryAgent),
    created: read(created),
    updated: read(updated),
    selected: read(selected),
    draftId: read(draftId),
    draftAdmission: read(draftAdmission),
  );
}

final SessionSchema session = sqliteTable('session', SessionSchema.new, (t) {
  check('one_session', t.singleton.equals(1)).on(t);
  check(
    'draft_pair',
    raw('(draft_id IS NULL) = (draft_admission IS NULL)'),
  ).on(t);
});
