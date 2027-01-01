import 'package:raindrop/raindrop.dart';

/// Generated migrations. Do not edit by hand.
final migrations = [
  const Migration('0000_session', '''
CREATE TABLE revisions (
  id TEXT PRIMARY KEY NOT NULL,
  version INTEGER NOT NULL UNIQUE CHECK(version >= 0),
  parent TEXT REFERENCES revisions(id),
  source TEXT REFERENCES revisions(id),
  digest TEXT NOT NULL,
  CHECK((parent IS NULL) = (version = 0))
) STRICT;

CREATE TABLE operations (
  id TEXT PRIMARY KEY NOT NULL,
  agent TEXT NOT NULL,
  body TEXT NOT NULL CHECK(json_valid(body))
) STRICT;

CREATE TABLE changes (
  revision TEXT NOT NULL REFERENCES revisions(id),
  ordinal INTEGER NOT NULL CHECK(ordinal >= 0),
  operation TEXT NOT NULL REFERENCES operations(id),
  PRIMARY KEY(revision, ordinal),
  UNIQUE(revision, operation)
) STRICT;

CREATE TABLE entries (
  agent TEXT NOT NULL,
  id TEXT NOT NULL UNIQUE,
  parent TEXT,
  evidence TEXT REFERENCES operations(id),
  body TEXT NOT NULL CHECK(json_valid(body)),
  PRIMARY KEY(agent, id),
  FOREIGN KEY(agent, parent) REFERENCES entries(agent, id)
) STRICT;

CREATE INDEX children ON entries(agent, parent);

CREATE TABLE placements (
  operation TEXT NOT NULL REFERENCES operations(id),
  ordinal INTEGER NOT NULL CHECK(ordinal >= 0),
  entry TEXT NOT NULL REFERENCES entries(id),
  PRIMARY KEY(operation, ordinal),
  UNIQUE(operation, entry)
) STRICT;

CREATE TABLE session (
  singleton INTEGER PRIMARY KEY CHECK(singleton = 1),
  id TEXT NOT NULL,
  directory TEXT NOT NULL,
  primary_agent TEXT NOT NULL,
  created INTEGER NOT NULL,
  updated INTEGER NOT NULL,
  selected TEXT NOT NULL REFERENCES revisions(id),
  draft_id TEXT,
  draft_admission TEXT REFERENCES operations(id),
  CHECK((draft_id IS NULL) = (draft_admission IS NULL))
) STRICT;
'''),
];
