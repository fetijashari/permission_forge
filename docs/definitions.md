# Definitions Files

A definitions file holds the access model the admins built: Permission Set groups, Permission Sets, their
Resources with fields, actions and rules, and their custom permissions. `PermissionForge::Definitions` writes one
(`export`), reads one strictly (`parse`) and compares one with what is stored (`plan`, a dry run). Nothing here
writes to the database: there is no import yet.

```ruby fragment
document = PermissionForge::Definitions.export                      # every set of the current tenant
File.write('definitions.json', document.to_json)

document = PermissionForge::Definitions.parse(File.read('definitions.json'))
plan = PermissionForge::Definitions.plan(document)
plan.counts      # => { added: 2, changed: 1, unchanged: 40, absent: 0, conflict: 0 }
plan.changed.each { |entry| puts "#{entry.kind} #{entry.name}: #{entry.changes.keys.join(', ')}" }
```

`export(sets: [uuid, ...])` writes only the named sets and the groups they belong to. A uuid the current tenant
has no set for raises `ArgumentError`.

## What a file holds

```json
{"checksum":"sha256:…","definitions":{"groups":[…],"sets":[…]},"format":"permission_forge/definitions","format_version":1}
```

- `groups`: each group's `uuid`, `name`, `description`, `is_active`, `is_editable`.
- `sets`: each set's columns (name, description, muting, activation conditions) and `group_uuid`, with its
  `resources` (each with `fields`, `actions` and `rules`) and its `custom_permissions` nested inside.
- Every record is matched by its `uuid`, never by its database id.

A file never holds:

- database ids, or the tenant column;
- who created or changed a record, and when;
- the acknowledgements of a sensitive field;
- assignments: who holds which set or group.

It does hold everything the admins typed into those records: names, labels, descriptions, a rule's failure message
and the value it compares a field with, a set's allowed IP ranges and hours. Keep a file as you keep the admin
screens' contents: it describes who may see what, and a rule's value may be a real name or number.

## The bytes

The JSON is canonical:

- the keys are sorted at every level;
- every key of the format is present, `null` when the value is not there;
- the rows are sorted by `uuid`;
- it is one line, with no whitespace.

The same definitions give the same bytes, whatever order the rows were stored in, so two exports can be compared
with `diff` or a checksum.

`checksum` is a SHA-256 over the canonical `definitions`. It proves integrity, not origin: it shows that the file
was not changed or cut short since it was written. It is not a signature. Anybody who edits a file can compute the
new checksum, so it says nothing about who wrote the file. If you need to know who wrote it, sign the file or move
it over a channel you trust.

`format_version` 1 is a contract. A later release that reads files differently will raise the version, and a release
refuses a version it does not read.

`PermissionForge::Definitions::Document` is not `PermissionForge::Admin::Exports::Document`. That one is the admin
screens' CSV and JSON export of the audit log and of who holds which set.

## Reading a file

`parse` takes the file's text and returns a `PermissionForge::Definitions::Document`. It raises
`PermissionForge::Definitions::InvalidDocument` at the first problem, and nothing else. The error's `code` says
which problem it is (`:too_large`, `:unknown_key`, `:checksum_mismatch`, ...), and its `path` says where, as in
`definitions.sets[0].resources[1].name`.

- The file is plain JSON. No object is created from it, no Symbol from its keys, and no name in it is looked up as
  a constant.
- At most 32 MiB are read. A larger file is refused before it is parsed. The file must be valid UTF-8, and nest no
  deeper than the format does.
- A key the format does not have is refused, and so is a key the format has that is missing, or a key written twice
  in one object.
- A value of the wrong type is refused, and so is a string longer than its column holds.
- A uuid may appear once per kind.
- Resource names, field names and action names may appear once under their parent, and a custom permission key
  once per set.
- A set's `group_uuid` must name a group in the file.
- Last, the checksum must match.

## The dry run

`plan` compares a Document with the stored definitions of the current tenant and returns a
`PermissionForge::Definitions::Plan`. It has one `PermissionForge::Definitions::Plan::Entry` per record, and each
entry has a `kind`, `uuid`, `status`, `parent_uuid`, `name`, `changes` and `reason`.

| Status | Meaning |
| --- | --- |
| `:added` | In the file, not stored |
| `:changed` | Stored under the same parent with other values. `changes` names each column as `[stored, in the file]` |
| `:unchanged` | Stored as the file has it |
| `:absent` | Stored, not in the file. This is a group or set of the tenant, or a record under a set or Resource the file holds |
| `:conflict` | The uuid is stored under another set or Resource (`reason` `:other_parent`). A record never moves |

`plan.skipped` lists the kinds it could not compare. That is `:custom_permission` on a database without the custom
permissions table.

The plan reads one query per kind, whatever the number of rows, and writes nothing: no row, no audit event, no
cache entry.

## Tenancy

With a tenant model configured ([Multi-Tenancy](multi-tenancy.md)), `export` and `plan` see the current tenant's
rows only. Without a current tenant, both raise `PermissionForge::Definitions::TenantRequired`. `parse` reads no
rows, so it needs no tenant.

A uuid that belongs to another tenant plans exactly as one that exists nowhere: `:added`. A plan never says whether
another tenant has a record. In the same way, `export(sets: [uuid])` refuses another tenant's uuid with the same
error as an unknown one.
