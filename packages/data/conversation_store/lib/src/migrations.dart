import 'package:raindrop/raindrop.dart';

/// Generated migrations. Do not edit by hand.
final migrations = [
  const Migration(
    '0000_session',
    '''
CREATE TABLE "revisions" (
  "id" TEXT PRIMARY KEY,
  "version" INTEGER NOT NULL,
  "parent" TEXT REFERENCES "revisions"("id"),
  "source" TEXT REFERENCES "revisions"("id"),
  "digest" TEXT NOT NULL,
  CONSTRAINT "version_range" CHECK ("version" >= 0),
  CONSTRAINT "root_version" CHECK ((parent IS NULL) = (version = 0))
) STRICT;

CREATE TABLE "operations" (
  "id" TEXT PRIMARY KEY,
  "agent" TEXT NOT NULL,
  "body" TEXT NOT NULL,
  CONSTRAINT "valid_operation" CHECK (json_valid(body))
) STRICT;

CREATE TABLE "changes" (
  "revision" TEXT NOT NULL REFERENCES "revisions"("id"),
  "ordinal" INTEGER NOT NULL,
  "operation" TEXT NOT NULL REFERENCES "operations"("id"),
  CONSTRAINT "change_ordinal" CHECK ("ordinal" >= 0)
) STRICT;

CREATE TABLE "entries" (
  "agent" TEXT NOT NULL,
  "id" TEXT PRIMARY KEY,
  "parent" TEXT,
  "evidence" TEXT REFERENCES "operations"("id"),
  "body" TEXT NOT NULL,
  FOREIGN KEY ("agent", "parent") REFERENCES "entries"("agent", "id"),
  CONSTRAINT "valid_entry" CHECK (json_valid(body))
) STRICT;

CREATE TABLE "placements" (
  "operation" TEXT NOT NULL REFERENCES "operations"("id"),
  "ordinal" INTEGER NOT NULL,
  "entry" TEXT NOT NULL REFERENCES "entries"("id"),
  CONSTRAINT "placement_ordinal" CHECK ("ordinal" >= 0)
) STRICT;

CREATE TABLE "session" (
  "singleton" INTEGER PRIMARY KEY,
  "id" TEXT NOT NULL,
  "directory" TEXT NOT NULL,
  "primary_agent" TEXT NOT NULL,
  "created" INTEGER NOT NULL,
  "updated" INTEGER NOT NULL,
  "selected" TEXT NOT NULL REFERENCES "revisions"("id"),
  "draft_id" TEXT,
  "draft_admission" TEXT REFERENCES "operations"("id"),
  CONSTRAINT "one_session" CHECK ("singleton" = 1),
  CONSTRAINT "draft_pair" CHECK ((draft_id IS NULL) = (draft_admission IS NULL))
) STRICT;

CREATE UNIQUE INDEX "revision_version" ON "revisions" ("version");

CREATE UNIQUE INDEX "change_order" ON "changes" ("revision", "ordinal");

CREATE UNIQUE INDEX "change_once" ON "changes" ("revision", "operation");

CREATE UNIQUE INDEX "agent_entry" ON "entries" ("agent", "id");

CREATE INDEX "children" ON "entries" ("agent", "parent");

CREATE UNIQUE INDEX "placement_order" ON "placements" ("operation", "ordinal");

CREATE UNIQUE INDEX "placement_once" ON "placements" ("operation", "entry");''',
  ),
];
