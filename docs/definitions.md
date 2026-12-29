# Definitions Files

A definitions file holds the access model the admins built: Permission Set groups, Permission Sets, their
Resources with fields, actions and rules, and their custom permissions. `PermissionForge::Definitions` writes one
(`export`), reads one strictly (`parse`), compares one with what is stored (`plan`, a dry run) and writes one into
the database (`import`, see [Importing a file](#importing-a-file)). `export`, `parse` and `plan` write nothing.

```ruby fragment
document = PermissionForge::Definitions.export                      # every set of the current tenant
File.write('definitions.json', document.to_json)

document = PermissionForge::Definitions.parse(File.read('definitions.json'))
plan = PermissionForge::Definitions.plan(document)
plan.counts      # => { added: 2, changed: 1, unchanged: 40, absent: 0, removed: 0, conflict: 0 }
plan.changed.each { |entry| puts "#{entry.kind} #{entry.name}: #{entry.changes.keys.join(', ')}" }

PermissionForge::Definitions.import(document, actor: 'release pipeline', reason: 'reviewed access model')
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
| `:changed` | Stored under the same parent with other values. `changes` names each column as `[stored, in the file]`, the file's value as the model would store it (a blank label, the spacing of an IP list) |
| `:unchanged` | Stored as the file has it, or as the model would store the file's value |
| `:absent` | A group or set of the tenant the file does not hold. An import leaves it as it is |
| `:removed` | Stored, not in the file, under a set or Resource the file holds, or under a Resource the import removes. An import removes it |
| `:conflict` | The uuid is stored under another set or Resource (`reason` `:other_parent`). A record never moves |

`plan.skipped` lists the kinds it could not compare. That is `:custom_permission` on a database without the custom
permissions table.

The plan reads one query per kind, whatever the number of rows, and writes nothing: no row, no audit event, no
cache entry.

## Importing a file

```ruby fragment
file = File.read('definitions.json')
result = PermissionForge::Definitions.import(file, dry_run: true)   # read this first
result.plan.removed.each { |entry| puts "#{entry.kind} #{entry.name} is removed" }
result.counts[:rule]   # => { added: 1, changed: 0, removed: 2 }

result = PermissionForge::Definitions.import(file, actor: 'release pipeline', reason: 'reviewed access model')
result.applied?        # => true
```

`import(document, dry_run: false, actor: nil, reason: nil)` takes a Document or the file's text. Text is read by
`parse` first, so a file `parse` refuses (an unknown `format_version`, a checksum that does not match, ...) is
refused before any row is read. `dry_run: true` returns the plan and writes nothing; `dry_run` takes `true` or
`false` only. The answer is a `PermissionForge::Definitions::ImportResult`: the `plan`, `applied?` (whether anything
was written), `counts` per kind (added, changed, removed) and `cache` (see below).

**Read the dry run first.** The import writes what its plan lists, plus what the models' own callbacks change when
they save it: a renamed field or action whose label was generated for its old name is relabelled with the new name.
It can still refuse what the plan lists, at the moment it writes: a record the is_editable lock does not let change,
a record the models refuse (a validation, a name another row has, a uuid already taken), or a write that ran at the
same time. The dry run judges neither the locks nor the models' validations, and it takes no lock. It writes
nothing, but to compare a changed record it runs that model's validation callbacks, before and after, on a copy in
memory, so a callback your application added to a permission model runs during a plan or a dry run too.

A uuid is unique across the whole database, not per tenant. An import refuses a uuid that a record of another tenant
already has, so the refusal shows that such a record exists somewhere, though nothing of it is read or named.

### What an import changes

Every record is matched by uuid.

- Groups and sets in the file are created, or brought to the file's values.
- Under a set the file holds, its Resources (with their fields, actions and rules) and its custom permissions are
  created, changed, and removed when the file does not hold them. The plan lists each removal as `:removed`, the
  fields, actions and rules of a Resource it removes included.
- A group or set the file does not hold is left as it is (`:absent`). An import never deletes a group or a set: do
  that on the admin screens.
- Who holds a set and who belongs to a group are never touched. A file can still change what the holders of a set
  may do (switch the set off, make it a Muting Permission Set, remove a rule or a muting row): each of those is a
  `:changed` or `:removed` entry of the dry run.
- A uuid stored under another set or Resource (`:conflict`) refuses the import: a record never moves.

### How it writes

- In one transaction, all or nothing. It first takes a lock for the tenant (on PostgreSQL an advisory lock, on MySQL
  a named lock), so a second import into the same tenant waits for the first to end, also in a tenant with no group or
  set yet. Then it locks every group and set of the tenant (a row lock; SQLite takes neither lock and runs one write at
  a time), and only then reads its plan. What waits for the import: another import, the set editor's batched save (the
  set page, a Resource's page and a field's form, which lock their set's row), and on PostgreSQL with the install
  migration's foreign keys every new row that names one of those sets or groups (a holder added to a set, a member
  added to a group). Other saves do not wait: a rule, field, action or Resource saved on its own page or through the
  JSON API, a deletion, a group's page. Such a save can land between the plan and the write; when the row the plan read
  was removed meanwhile, or the database stops one of the two (a deadlock, a lock wait that ran out), the import is
  refused with `:concurrent` and writes nothing: run it again. The transaction holds the locks for the whole write:
  import a large file when few people edit access.
- Through the models: every save and destroy runs their validations and callbacks, so an import stores nothing the
  admin screens could not store. `parse` checks the shape of a file; the models check its values. An unknown
  operator, a rule on a secret column or one whose value its column cannot hold, a set name another set has, a custom
  permission key nobody declares, an hour of 99: each refuses the import.
- An unchanged record is not saved. A record is compared on what its model would store: the file's values with the
  model's normalization run (a blank label, the spacing of an IP list), so a value the model stores in another form
  than the file's plans as unchanged once it is stored.
- Removals come first, then parents before their children. A row that takes a name another row of the file gives up
  is saved after that row. Two rows that swap names are refused by the models' uniqueness check: import in two steps.
- A value a model normalizes is stored normalized, and the plan shows the change as the model would store it: a
  second import of the same file writes nothing, no event and no cache work. One exception: a rename that relabels
  a row (above) stores a label the file does not have, so the next import of the same file writes the file's label
  back. Put the new label in the file with the new name to avoid it.
- A field the import shows in the clear where it was masked or hidden, or under a new name, loses its "This is
  intended" acknowledgement, so the privacy audit asks about it again. A new field arrives without one.

A refusal raises `PermissionForge::Definitions::ImportRefused`, and nothing is written. Its `code` is `:conflict`,
`:locked`, `:invalid` or `:concurrent`; `kind` and `uuid` name the record of the file, `errors` holds the model's
messages, and the message names the record (and, for a lock, the locked record). A deadlock or a lock wait that ran
out names no record: `kind` and `uuid` are nil.

### Locks

The is_editable lock is judged on the stored records, before anything is written, as on the admin screens: a change
to a record that is not editable (itself, its Resource or its set), a row added under one, a row removed from one,
or a set moved into or out of a group that is not editable, refuses the whole import and names the locked record. A
locked record the file leaves unchanged passes. A file cannot unlock a record: turning `is_editable` on is a change
of a locked record. A file may lock a record, and a new set may arrive locked with its rows.

### Audit and cache

Each row writes its own event (`resource.created`, `resource_field.updated`, `permission_set_rule.destroyed`, ...),
as the admin screens write them, under one correlation id, with the `actor` and the `reason`. A label as `actor` is
a system actor. Then one `definitions.imported` event holds the counts per kind, the format version and the file's
checksum, and no value of the file ([Audit log](audit-log.md)). An import that writes nothing writes no event. Under
`audit_change_failure_strategy = :raise` (the default) an event that cannot be written rolls the import back.

The holders of every changed set lose their cached permissions once, after the commit. `result.cache` is the
operation's cache outcome: `work: false` when nothing was written, and `confirmed: nil` inside a transaction of
yours, whose commit runs the invalidations.

### Who may import

`actor:` takes what the other services take: a user record (decorated or not), an `Audit::Actor`, a Hash
(`type:`, `id:`, `label:`), a label (a system actor), or nil, which keeps the actor already in force.

`import` is a Ruby call: the authorization hooks of the admin screens and the API are not asked, and there is no
route, screen or rake task. Decide in your own code who may run it. Import only files you trust: the checksum proves
integrity, not origin, and anybody who can edit a file can compute its new checksum.

## Tenancy

With a tenant model configured ([Multi-Tenancy](multi-tenancy.md)), `export` and `plan` see the current tenant's
rows only. Every one of their reads names the tenant itself, so they read the same rows inside an `unscoped`
block of the models, and they read every row of the tenant, whatever default scope the application added to the
gem's models (without a tenant model, the reads go through those default scopes). The tenant is read once, when
the call begins: a tenant switched or cleared while the call runs (by a SQL subscriber, say) changes none of its
reads. A row without a tenant (stored before tenancy was switched on) is in no export. `import` reads the tenant
once in the same way: its plan, its lock walk, the rows it adds and its `definitions.imported` event all keep the
tenant of the moment the call began.
Without a current tenant, both raise `PermissionForge::Definitions::TenantRequired`. `parse` reads no rows, so it
needs no tenant.

A uuid that belongs to another tenant plans exactly as one that exists nowhere: `:added`. A plan never says whether
another tenant has a record. In the same way, `export(sets: [uuid])` refuses another tenant's uuid with the same
error as an unknown one.

`import` writes the current tenant's rows only, and raises `TenantRequired` without a current tenant. It never
reads, changes or removes another tenant's row. A uuid is unique across the database, though: a uuid another tenant
holds is refused as `:invalid` ("UUID has already been taken"), and the message says nothing of whose row holds it.
So a file cannot be imported into a second tenant of the database it was exported from while the first still holds
those rows.
