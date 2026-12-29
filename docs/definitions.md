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
has no set for raises `ArgumentError`; its message names the first five such uuids as `parse` names a value.

`export` asks no permission of its own: whoever may call it reads every definition of the tenant. Decide in your
own code who may run it. `export` and `plan` read the gem's tables and need each of them, except the custom
permissions table (see below).

`#to_json` is the file. Another encoder (`ActiveSupport::JSON.encode(document)`, or a Hash that holds the document)
writes `as_json` with its own key order: that text still parses to the same Document, but it is not the canonical
file.

## What a file holds

```json
{"checksum":"sha256:…","definitions":{"groups":[…],"sets":[…]},"format":"permission_forge/definitions","format_version":1}
```

- `groups`: each group's `uuid`, `name`, `description`, `is_active`, `is_editable`.
- `sets`: each set's columns (name, description, muting, activation conditions) and `group_uuid`, with its
  `resources` (each with `fields`, `actions` and `rules`) and its `custom_permissions` nested inside.
- Every record is matched by its `uuid`, never by its database id. Uuids and names are compared byte for byte: a
  uuid in upper case, or with a space before it, is another uuid, and two names that differ only by case or by
  Unicode normal form are two names.

A file never holds:

- database ids, or the tenant column;
- who created or changed a record, and when;
- the acknowledgements of a sensitive field;
- assignments: who holds which set or group;
- a column your application added to the gem's tables: a file holds the format's columns only.

It does hold everything the admins typed into those records: names, labels, descriptions, a rule's failure message
and the value it compares a field with, a set's allowed IP ranges and hours. Keep a file as you keep the admin
screens' contents: it describes who may see what, and a rule's value may be a real name or number.

## The bytes

The JSON is canonical:

- the keys are sorted at every level;
- every key of the format is present, `null` when the value is not there;
- the rows are sorted by `uuid`;
- it is one line, with no whitespace;
- every character is written as it is, except the ones JSON must escape and U+2028 and U+2029, always written as
  `\u2028` and `\u2029`. The bytes and the checksum are the same whichever JSON generator the process loaded (Oj
  standing in for `JSON` included).

A Document sorts the rows itself. So the same definitions give the same bytes and the same checksum whatever order
the rows were stored in, or written in: a file whose rows come in another order is read as the same Document, equal
(`==`) to the export it was made from, and its `to_json` is the canonical file. Two exports can be compared with
`diff` or a checksum.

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
`PermissionForge::Definitions::InvalidDocument` at the first problem. The error's `code` says which problem it is
(`:too_large`, `:unknown_key`, `:checksum_mismatch`, ...). Where there is one, its `path` says where, as in
`definitions.sets[0].resources[1].name`; a refusal of the whole text (`:too_large`, `:invalid_encoding`,
`:malformed`, `:too_deep`, or a value that is not a String) has none. The message and the path quote at most 80
characters of a value or key of the file, and write a control or format character as an escape: no new line,
escape sequence or direction override of the file reaches them. `parse` reads no row, but it reads the column
limits of the gem's tables; a table that is not there holds its strings to the format's limit.

- The file is plain JSON, read the same way on every json version: no comment, no `NaN`, no byte order mark. No
  object is created from it, no Symbol from its keys, and no name in it is looked up as a constant.
- A String over 32 MiB is refused before it is parsed. (`File.read` reads the whole file first: check the file's
  size yourself before you read one you did not write.) The file must be valid UTF-8, and nest no deeper than the
  format does. Reading takes time and memory in proportion to the size. In our measurements a 32 MiB file of groups
  took about 3 seconds and up to 560 MiB more memory, and a 32 MiB file built to be costly took up to about 9
  seconds, or up to 2 GiB of memory (millions of empty objects, which JSON builds before the format is checked).
  Hold a file from a source you do not trust to a lower size limit of your own.
- A key the format does not have is refused, and so is a key the format has that is missing, or a key written twice
  in one object, at any depth. A key written with escapes is compared as it reads: `"\u006eame"` is `"name"`.
- A `\u` escape of a UTF-16 surrogate without its partner (a high one not followed by a low one, or a lone low one)
  is refused in every string, a key or a value: json versions read one differently.
- A number of more than 20 characters is refused before it is converted. Every number of the format is an integer
  of a 32-bit column.
- A value of the wrong type is refused, and so is a string longer than its column holds: the column's own limit in
  the database that reads the file, else 65,535 characters. A file written on one database can be refused on
  another whose columns are shorter.
- A uuid may appear once per kind.
- Resource names, field names and action names may appear once under their parent, and a custom permission key
  once per set.
- A set's `group_uuid` must name a group in the file.
- Last, the checksum must match.

`parse` checks the shape of a file, not whether the models would take its values. An hour of 99, an IP list that
is not one, an unknown operator or mask strategy, a NUL byte in a name, or a Resource name that is no model all
parse, and a plan lists them as `:added` or `:changed`.

`export` is held to the same checks, so it never writes a file `parse` refuses. A stored value a file cannot hold
(a description longer than 65,535 characters on a database whose column has no limit, a value that is not valid
UTF-8, NULL in a column the format never leaves empty) raises `InvalidDocument` from `export`, with the code and a
message that names the record's kind and uuid. So does an export whose file would be larger than the 32 MiB
`parse` reads (`:too_large`): export fewer sets at a time, with `export(sets: [uuid, ...])`.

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
rows only. Every one of their reads names the tenant itself, so they read the same rows inside an `unscoped`
block of the models, and they read every row of the tenant, whatever default scope the application added to the
gem's models (without a tenant model, the reads go through those default scopes). The tenant is read once, when
the call begins: a tenant switched or cleared while the call runs (by a SQL subscriber, say) changes none of its
reads. A row without a tenant (stored before tenancy was switched on) is in no export.
Without a current tenant, both raise `PermissionForge::Definitions::TenantRequired`. `parse` reads no rows, so it
needs no tenant.

A uuid that belongs to another tenant plans exactly as one that exists nowhere: `:added`. A plan never says whether
another tenant has a record. In the same way, `export(sets: [uuid])` refuses another tenant's uuid with the same
error as an unknown one.
