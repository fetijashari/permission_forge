# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/). PermissionForge is pre-1.0: a minor version may change
defaults, and every such change is listed under **Changed** with its opt-out.

## [Unreleased]

## [0.17.0] - 2026-12-29

### Added

- **`PermissionForge::Services::RuleMatchCount` counts the records a rule lets through, under the viewer's own
  access: "N of M records you can read".** M is the rows of `scope:` the viewer's own rules let through, N those the
  rule also lets through, both compiled by the rule applier. Stricter than the read paths, whatever
  `nil_user_strategy` and `no_read_access_strategy` say: no number (`:unavailable`, with the reason) without a viewer,
  without Read on the model, for a compared field the viewer does not read as stored (hidden, masked, unconfigured and
  blocked, a column the model ignores, also on a loaded single-table subclass: the attribute guard's own decision,
  whatever a mask strategy returns) or named with a schema its model's table is not named with, a secret column, an
  operator that is not built in (or a built-in one whose strategy the application replaced), a join rule counted in a
  `scope:` (`path_outside_scope`: a scope bounds the rule's model, not the rows the join reads on its path) or whose
  path the viewer cannot read whole (a model on it, a `:through` model included, a key or type column the join
  compares, judged on the model the path starts from, an association scope, a joined model's default scope on other
  columns or with a limit, an offset, a group, a having, a FROM or WITH of its own or a select written in SQL, a
  `has_and_belongs_to_many` join), a `scope:` or default scope with a limit, an offset, a group, a having, a distinct, a
  lock, a FROM or WITH of its own, a default scope with a select written in SQL, or, with `tenant_model` set, without
  a `scope:` and a current tenant.
  `scope:` may be a callable, called once and only when a count follows. A rule that compares the current user is
  counted only for the person passed as `as:` (`:per_person` otherwise). Each count stops at `limit + 1` counted rows
  (`:over_limit`) and, on PostgreSQL and MySQL (not MariaDB), at a statement timeout (`:timeout`) never later than one
  the database already holds; the previous PostgreSQL `statement_timeout` comes back, and a caller's open transaction
  stays usable. An `as:` without an id, a limit or a timeout out of range raise `ArgumentError`
  ([Row-Level Rules](docs/row-level-rules.md#counting-the-records-a-rule-lets-through)).
  <!-- pin: test/permission_forge/services/rule_match_count_test.rb#a rule with matches, with none, with every readable record, and a refused rule -->
  <!-- pin: test/permission_forge/services/rule_match_count_test.rb#the count stops at the limit and says more than -->
  <!-- pin: test/permission_forge/services/rule_match_count_test.rb#a rule that compares the current user is counted only for a named person -->
  <!-- pin: test/permission_forge/services/rule_match_count_test.rb#a rule the applier cannot read counts nothing and runs no error -->
  <!-- pin: test/permission_forge/services/rule_match_count_test.rb#the statement timeout stops a slow count, leaves the connection usable and restores the previous timeout -->
  <!-- pin: test/permission_forge/security/rule_match_count_access_test.rb#the answer equals what the viewer could count by reading -->
  <!-- pin: test/permission_forge/security/rule_match_count_access_test.rb#rows and values the viewer cannot read do not change the answer -->
  <!-- pin: test/permission_forge/security/rule_match_count_access_test.rb#no viewer, no Read, a masked or hidden field, a secret column: no number under the shipped defaults -->
  <!-- pin: test/permission_forge/security/rule_match_count_access_test.rb#a field a loaded single-table subclass hides gives no number -->
  <!-- pin: test/permission_forge/security/rule_match_count_access_test.rb#a join rule is counted only when every model on its path is readable and unrestricted for the viewer -->
  <!-- pin: test/permission_forge/security/rule_match_count_access_test.rb#with a tenant model, a count needs a scope and a current tenant -->
  <!-- pin: test/permission_forge/security/rule_match_count_join_test.rb#a join rule gives no number through a key the viewer cannot read, on either side of the join -->
  <!-- pin: test/permission_forge/security/rule_match_count_join_test.rb#a has_many :through rule gives no number unless the viewer reads the join model whole -->
  <!-- pin: test/permission_forge/security/rule_match_count_join_test.rb#an association with a scope of its own gives no number -->
  <!-- pin: test/permission_forge/security/rule_match_count_join_test.rb#a joined model's default scope is read like the join: on a column the viewer cannot read, no number -->
  <!-- pin: test/permission_forge/security/rule_match_count_join_test.rb#a mask strategy that hands back its input still gives no number -->
  <!-- pin: test/permission_forge/security/rule_match_count_join_test.rb#an operator that is not built in gives no number -->
  <!-- pin: test/permission_forge/security/rule_match_count_join_test.rb#a model that inherits an association from an abstract parent gives no number through a key it hides -->
  <!-- pin: test/permission_forge/security/rule_match_count_join_test.rb#a model with a table of its own gives no number through an inherited key it hides, its parent reading it -->
  <!-- pin: test/permission_forge/security/rule_match_count_join_test.rb#a single-table subclass is judged on its own entries for a key it inherits from its base -->
  <!-- pin: test/permission_forge/security/rule_match_count_join_test.rb#a join to a single-table subclass is counted when its type column is read as stored, and refused when it is hidden -->
  <!-- pin: test/permission_forge/security/rule_match_count_join_test.rb#a has_many as: link gives no number when its type column is hidden -->
  <!-- pin: test/permission_forge/security/rule_match_count_join_test.rb#a :through whose source has a scope of its own gives no number -->
  <!-- pin: test/permission_forge/security/rule_match_count_join_test.rb#a joined model whose default scope cannot be evaluated gives no number, and raises nothing -->
  <!-- pin: test/permission_forge/security/rule_match_count_join_test.rb#a has_and_belongs_to_many path gives no number: its join model is no Resource a set holds -->
  <!-- pin: test/permission_forge/services/rule_match_count_test.rb#a scope with a limit, an offset, a group, a having or a distinct gives no number -->
  <!-- pin: test/permission_forge/services/rule_match_count_test.rb#a timeout inside the caller's transaction keeps that transaction, its rows and its own timeout -->
  <!-- pin: test/permission_forge/security/rule_match_count_join_test.rb#an association a parent declares is judged on the subclass's own key, for a subclass with a table of its own -->
  <!-- pin: test/permission_forge/security/rule_match_count_join_test.rb#a join to a model gives no number while a loaded single-table subclass of it is read through rules of the viewer -->
  <!-- pin: test/permission_forge/security/rule_match_count_join_test.rb#a joined model's default scope that joins, or uses or or not, gives no number; a list of values is counted -->
  <!-- pin: test/permission_forge/security/rule_match_count_join_test.rb#a link joined on more than one column gives no number -->
  <!-- pin: test/permission_forge/security/rule_match_count_join_test.rb#an unconfigured field is counted under pass_through and warn, never under block or mask_all -->
  <!-- pin: test/permission_forge/services/rule_match_count_test.rb#a column the model ignores gives no number, under every unconfigured-field strategy -->
  <!-- pin: test/permission_forge/services/rule_match_count_test.rb#a name qualified with a schema its table is not named with gives no number, and runs nothing -->
  <!-- pin: test/permission_forge/services/rule_match_count_test.rb#a built-in operator the host gave another strategy, and an operator the host added, give no number -->
  <!-- pin: test/permission_forge/services/rule_match_count_test.rb#a join rule gives no number in a scope, whatever the joined rows; a filter rule is counted in it -->
  <!-- pin: test/permission_forge/services/rule_match_count_test.rb#a scope with a lock, a FROM or a WITH of its own gives no number, nor a model whose default scope locks -->
  <!-- pin: test/permission_forge/services/rule_match_count_test.rb#a scope of any other shape is counted as the rows it holds, or gives no number -->
  <!-- pin: test/permission_forge/services/rule_match_count_test.rb#a callable scope is called once, only when a count follows; nil from it is no count -->
  <!-- pin: test/permission_forge/services/rule_match_count_test.rb#the arguments are checked -->
  <!-- pin: test/permission_forge/services/rule_match_count_test.rb#on PostgreSQL a stricter statement_timeout of the session or of the caller's transaction still stops the count -->
  <!-- pin: test/permission_forge/services/rule_match_count_test.rb#inside a caller's transaction a count keeps its timeout and its rows, and the transaction commits -->
  <!-- pin: test/permission_forge/services/rule_match_count_test.rb#on MySQL a session max_execution_time shorter than the count timeout still stops the count -->
  <!-- pin: test/permission_forge/services/rule_match_count_test.rb#MariaDB gets no timeout of the count; MySQL a hint never longer than its session limit -->
- **The rule builder can count the records a rule lets through, when `config.admin_rule_match_count` is set** (off by
  default: no button, and the count route answers as a missing page, on a locked Resource too). `true` counts among
  every row of the model; a lambda `(controller, model_class)` returns the relation to count in, or nil to leave a
  model out, and is asked only when a count follows (a join rule gives no number under it); with `tenant_model` set
  only a lambda turns it on. The count runs when **Count records** is pressed, never while typing, without JavaScript
  too; with it the panel shows a number only for the rule on screen (emptied when a value or the join choice changes,
  "Counting…" while a count runs, a failed request said as such). Each count is recorded as the new admin event
  `admin.rule_match_counted` with the Resource and the outcome, never the rule's value, the numbers or a reason
  ([Admin UI](docs/admin-ui.md#counting-the-records-a-rule-lets-through)).
  <!-- pin: test/permission_forge/html/rule_match_count_test.rb#off by default: no control, and the route answers as a missing page -->
  <!-- pin: test/permission_forge/html/rule_match_count_test.rb#a count says N of M records you can read, with the hints for none and for every record -->
  <!-- pin: test/permission_forge/html/rule_match_count_test.rb#works as a page without JavaScript and as a fragment -->
  <!-- pin: test/permission_forge/html/rule_match_count_test.rb#the count is recorded as one event without the rule value, and nothing else changes -->
  <!-- pin: test/permission_forge/html/rule_match_count_test.rb#with a tenant model, true is not enough and a request without a tenant gets no count -->
  <!-- pin: test/permission_forge/html/rule_match_count_test.rb#the rows of another tenant are never counted -->
  <!-- pin: test/permission_forge/html/rule_match_count_test.rb#the lambda's relation is the outer bound; nil from the lambda means no count for that model -->
  <!-- pin: test/permission_forge/html/rule_match_count_test.rb#a lambda that raises fails the request and counts nothing -->
  <!-- pin: test/permission_forge/html/rule_match_count_test.rb#a join rule through a key the acting admin cannot read gives no number -->
  <!-- pin: test/permission_forge/html/rule_match_count_test.rb#off: the count route is a missing page on a locked Resource too, before the lock is asked -->
  <!-- pin: test/permission_forge/html/rule_match_count_test.rb#the documented tenant lambda is not asked on a request without a tenant: no tenant, no count -->
  <!-- pin: test/permission_forge/html/rule_match_count_test.rb#the lambda is not asked for a count that is refused before any row is read -->
  <!-- pin: test/permission_forge/html/rule_match_count_test.rb#a join rule gives no number under the lambda: another tenant's rows on its path never tell -->
  <!-- pin: test/permission_forge/html/rule_match_count_test.rb#a join through a key hidden on a model with a table of its own gives no number, its parent reading it -->
  <!-- pin: test/permission_forge/html/rule_match_count_test.rb#the count event keeps no reason typed in the builder: the count saves nothing -->
  <!-- pin: test/permission_forge/html/rule_match_count_test.rb#the count panel carries what the page says while a count runs and when one fails, in the page language -->
- **The Rules tab counts a stored rule, and a rule that compares the current user for a person who holds the set.**
  Where `config.admin_rule_match_count` offers the rule builder's count, each stored rule of a granting Permission Set
  gets its own **Count records** control (none on a Muting Permission Set; offered on a locked set too, since a count
  changes nothing). It runs when pressed, never when the tab is drawn, without JavaScript too, through the same
  option, lambda and service as the builder's count, and gives its answer for every rule the save accepts (a stored
  rule the save would refuse today is counted as the rule applier reads it, where the builder says it is not
  complete); a rule that is turned off is counted and says it applies to nobody now. A rule that compares the current user says it depends on the person and lists
  the people who hold the set (an active assignment, within the people list, searchable); the one chosen is passed to
  `Services::RuleMatchCount` as `as:`, which changes the compared value, never the rows counted: the answer stays
  "N of M records you can read". A person who does not hold the set, or whom the people list leaves out, is not
  found, the same answer as an id that names nobody. The count is recorded as `admin.rule_match_counted`, the chosen
  person as its subject, never the rule's value
  ([Admin UI](docs/admin-ui.md#counting-a-stored-rule-from-the-rules-tab)).
  <!-- pin: test/permission_forge/html/rules_tab_match_count_test.rb#off by default: no control on the tab, and the route answers as a missing page -->
  <!-- pin: test/permission_forge/html/rules_tab_match_count_test.rb#on: one control per stored rule of a granting set, none on a Muting Permission Set -->
  <!-- pin: test/permission_forge/html/rules_tab_match_count_test.rb#the tab renders with no count query -->
  <!-- pin: test/permission_forge/html/rules_tab_match_count_test.rb#a rule that compares the current user offers the set's holders and counts for the chosen one -->
  <!-- pin: test/permission_forge/html/rules_tab_match_count_test.rb#somebody who does not hold the set, or whom the people list leaves out, is not found, exactly as an id that names nobody -->
  <!-- pin: test/permission_forge/html/rules_tab_match_count_test.rb#rows and values the viewer cannot read never change the answer, with a chosen holder too -->
  <!-- pin: test/permission_forge/html/rules_tab_match_count_test.rb#a locked set offers the count -->
  <!-- pin: test/permission_forge/html/rules_tab_match_count_test.rb#a count is recorded as one event naming the chosen person, without the rule value, and nothing else changes -->
- **Definitions files: the access model as one canonical JSON file.** `PermissionForge::Definitions.export` (or
  `export(sets: [uuid, ...])`) returns a `Definitions::Document` of the groups, Permission Sets, Resources, fields,
  actions, rules and custom permissions, each matched by uuid. `#to_json` is the file. It has sorted keys, null for
  an empty value, U+2028 and U+2029 as escapes (the same bytes whichever JSON generator is loaded) and rows sorted
  by uuid (a Document sorts them, so a file written in another row order is read as the same Document, equal to the
  export), so the same definitions give the same bytes. It never holds a database id, the tenant column, authors,
  timestamps, acknowledgements or assignments. `checksum` is a SHA-256 over the definitions: it proves the file was
  not changed or cut short, not who wrote it. `format_version` 1 is a contract.
  `export` is held to the checks of `parse`: a stored value a file cannot hold (longer than the format allows, not
  valid UTF-8, NULL where a file never is) raises `Definitions::InvalidDocument` naming the record, and is never
  written; so does a file larger than `parse` reads (`:too_large`, pointing to `export(sets:)`)
  ([Definitions Files](docs/definitions.md)).
  <!-- pin: test/permission_forge/definitions/export_test.rb#export, parse, export again gives the same bytes -->
  <!-- pin: test/permission_forge/definitions/export_test.rb#the bytes do not depend on row order -->
  <!-- pin: test/permission_forge/definitions/export_test.rb#the bytes and the checksum do not depend on the JSON generator: with Oj standing in for JSON they are the same -->
  <!-- pin: test/permission_forge/definitions/export_test.rb#a file is canonical JSON: sorted keys, null for an empty value, rows by uuid, one line -->
  <!-- pin: test/permission_forge/definitions/export_test.rb#the checksum is a SHA-256 over the canonical definitions -->
  <!-- pin: test/permission_forge/definitions/export_test.rb#every column of the seven tables is placed: exported or named as left out -->
  <!-- pin: test/permission_forge/definitions/export_test.rb#no id, tenant, author, timestamp, acknowledgement, assignment or membership is in a file -->
  <!-- pin: test/permission_forge/definitions/export_test.rb#an export of chosen sets holds those sets and only their groups -->
  <!-- pin: test/permission_forge/definitions/table_prefix_test.rb#with a table prefix, export and plan read the prefixed tables -->
  <!-- pin: test/permission_forge/definitions/export_test.rb#a file whose rows come in another order is read as the export: the same bytes, checksum and document -->
  <!-- pin: test/permission_forge/definitions/export_test.rb#a stored value longer than the format allows is refused by export, never written -->
  <!-- pin: test/permission_forge/definitions/export_test.rb#a stored value that is not UTF-8, or NULL where a file never is, is refused by export, never written -->
  <!-- pin: test/permission_forge/definitions/export_test.rb#an export larger than parse reads is refused, never written, and the message points to export(sets:) -->
- **`PermissionForge::Definitions.parse` reads a file strictly, the same on every json version.** It parses plain
  JSON: no object is created from it, no Symbol from its keys and no constant is looked up. It refuses a String over
  32 MiB, or one that is not valid UTF-8, before parsing it. One pass over the text, before JSON reads it and in
  time and memory linear in its size, refuses a comment or anything else that is not JSON, deep nesting, a key
  written twice in one object at any depth (a key written with escapes compared as it reads), a surrogate escape
  without its partner in any string, and a number of more than 20 characters (never converted). Then it refuses an
  unknown or missing key, a wrong type, a string longer than its column, a duplicate uuid or name, a set naming a
  group the file does not hold, and a checksum that does not match. Every refusal raises
  `Definitions::InvalidDocument` with a `code` and, where there is one, the `path` of the problem; a message quotes
  at most 80 characters of the file, its control and format characters (a new line, an escape sequence, a direction
  override) written as escapes.
  <!-- pin: test/permission_forge/security/definitions_parse_test.rb#a document over the size cap is refused before it is parsed -->
  <!-- pin: test/permission_forge/security/definitions_parse_test.rb#an unknown key is refused, at every level -->
  <!-- pin: test/permission_forge/security/definitions_parse_test.rb#a duplicate uuid is refused -->
  <!-- pin: test/permission_forge/security/definitions_parse_test.rb#a checksum that does not match is refused -->
  <!-- pin: test/permission_forge/security/definitions_parse_test.rb#parsed with plain JSON: no object is created from the document and no symbol from its keys -->
  <!-- pin: test/permission_forge/security/definitions_parse_test.rb#a surrogate escape with no partner is refused in a value as in a key, before JSON reads it -->
  <!-- pin: test/permission_forge/security/definitions_parse_test.rb#a message and a path quote at most 80 characters of a value or key of the file -->
  <!-- pin: test/permission_forge/security/definitions_parse_test.rb#whatever a file holds, parse raises InvalidDocument and nothing else -->
  <!-- pin: test/permission_forge/security/definitions_parse_test.rb#a key twice is refused at every depth, and a key written with escapes as it reads -->
  <!-- pin: test/permission_forge/security/definitions_parse_test.rb#a key twice is refused before JSON reads the file, whatever the json version does with it -->
  <!-- pin: test/permission_forge/security/definitions_parse_test.rb#a run of millions of digits is refused before it is converted, in linear time -->
  <!-- pin: test/permission_forge/security/definitions_parse_test.rb#a comment, a trailing comma or text after the document is refused on every json version -->
  <!-- pin: test/permission_forge/security/definitions_parse_test.rb#the scanner's patterns are constants that repeat nothing without a bound, so a long run costs no memory -->
  <!-- pin: test/permission_forge/security/definitions_parse_test.rb#a string, white space or a key of millions of characters is read whole, in linear time -->
  <!-- pin: test/permission_forge/security/definitions_parse_test.rb#a hidden character of a file reaches no message or path as it is: new lines, escape sequences, overrides -->
  <!-- pin: test/permission_forge/security/definitions_parse_test.rb#invalid UTF-8 is refused -->
  <!-- pin: test/permission_forge/security/definitions_parse_test.rb#nesting past the format's depth is refused -->
  <!-- pin: test/permission_forge/security/definitions_parse_test.rb#a wrong type is refused -->
  <!-- pin: test/permission_forge/security/definitions_parse_test.rb#a string over its column length is refused -->
  <!-- pin: test/permission_forge/security/definitions_parse_test.rb#two Resources of one set, two fields of one Resource or two keys of one set with one name are refused -->
  <!-- pin: test/permission_forge/security/definitions_parse_test.rb#a child naming a parent the file does not hold is refused -->
  <!-- pin: test/permission_forge/security/definitions_parse_test.rb#an unknown format_version is refused -->
- **`PermissionForge::Definitions.plan` is the dry run.** It compares a Document with the stored definitions by
  uuid and returns a `Definitions::Plan` with one entry per record: `:added`, `:changed` (each column as
  `[stored, in the file]`), `:unchanged`, `:absent` (a group or set the file does not hold), `:removed` (a record
  under a set or Resource the file holds, which an import removes), or `:conflict` for a uuid stored under another
  parent. It reads
  one query per kind and writes nothing. With a tenant model, `export` and `plan` see the current tenant only (each
  of their reads names the tenant itself, read once when the call begins, so neither a caller's `unscoped` block
  nor a tenant switched inside the call changes them) and raise `Definitions::TenantRequired` without one. A uuid
  of another tenant plans exactly as one that exists nowhere.
  <!-- pin: test/permission_forge/definitions/plan_test.rb#the dry run lists what is added, what changed in which columns, and what is here but not in the file -->
  <!-- pin: test/permission_forge/definitions/plan_test.rb#a uuid stored under another parent is a conflict, never a move -->
  <!-- pin: test/permission_forge/definitions/plan_test.rb#the dry run writes nothing -->
  <!-- pin: test/permission_forge/definitions/plan_test.rb#the dry run reads one query per kind, whatever the number of rows -->
  <!-- pin: test/permission_forge/definitions/plan_test.rb#a uuid of another tenant plans exactly as a uuid that exists nowhere -->
  <!-- pin: test/permission_forge/definitions/export_test.rb#with a tenant model and no current tenant, export and plan are refused -->
  <!-- pin: test/permission_forge/definitions/export_test.rb#an export holds only the current tenant's rows -->
  <!-- pin: test/permission_forge/definitions/tenancy_test.rb#a tenant switched inside an export, after its first read, changes nothing in the file -->
  <!-- pin: test/permission_forge/definitions/tenancy_test.rb#a row of another tenant under this tenant's own parents is never exported or planned, for every kind -->
  <!-- pin: test/permission_forge/definitions/tenancy_test.rb#a uuid of another tenant plans exactly as one that exists nowhere, for every kind -->
  <!-- pin: test/permission_forge/definitions/tenancy_test.rb#another tenant's group, set, Resource, field, action, rule and custom permission are never absent -->
  <!-- pin: test/permission_forge/definitions/tenancy_test.rb#a caller's unscoped block does not widen an export or a plan -->
  <!-- pin: test/permission_forge/definitions/plan_test.rb#the definitions code never resolves a name: no const_get, constantize, send or eval -->
- **`PermissionForge::Definitions.import` writes a definitions file.** `import(document, dry_run: false, actor:,
  reason:)` takes a Document or the file's text (read by `parse` first). By uuid: groups and Permission Sets in the
  file are created or brought to the file's values; under a set the file holds, Resources, fields, actions, rules and
  custom permissions are created, changed, and removed when the file does not hold them. A set or group the file does
  not hold is left as it is and never deleted; who holds a set or belongs to a group is never touched; a uuid stored
  under another parent refuses the import. `dry_run: true` is the plan, which names every removal. The write runs in
  one transaction, under a lock on the tenant (a second import waits, also into a tenant with no set yet) and on the
  tenant's groups and sets, through the models: validations and callbacks run, a record whose file values the model
  would store as they are stored is not saved (a second import of the same file writes nothing), and a change to,
  under, or removing a record that is not editable refuses the whole import (a file cannot unlock a record). A refusal
  raises `Definitions::ImportRefused` naming the record, and nothing is written; a write that ran at the same time (a
  row removed meanwhile, a deadlock) is refused as `:concurrent`. Each row writes its own audit event under one correlation id, with the actor and the reason, plus one
  `definitions.imported` event with the counts and the checksum and no value; the holders of the changed sets lose
  their cached permissions once, after the commit, and the result carries the cache outcome. With a tenant model it
  writes the current tenant only, reads the tenant once (its lock walk and its summary event included), and is refused
  without one. The authorization hooks are not asked: the caller
  decides who may import ([Definitions Files](docs/definitions.md#importing-a-file)).
  <!-- pin: test/permission_forge/definitions/import_test.rb#export, import into an empty tenant, export again gives the same bytes -->
  <!-- pin: test/permission_forge/definitions/import_test.rb#an import applies exactly its dry run -->
  <!-- pin: test/permission_forge/definitions/import_test.rb#a second import writes nothing: no row, no event, no cache work -->
  <!-- pin: test/permission_forge/definitions/import_test.rb#the dry run writes nothing -->
  <!-- pin: test/permission_forge/definitions/import_test.rb#under a set the file holds, a row the file does not hold is removed; a set or group the file does not hold is untouched; no set or group is deleted -->
  <!-- pin: test/permission_forge/definitions/import_test.rb#the dry run names every removal, also the rows under a Resource it removes -->
  <!-- pin: test/permission_forge/definitions/import_test.rb#who holds a set and who belongs to a group is never touched -->
  <!-- pin: test/permission_forge/definitions/import_test.rb#a row that exists under another parent is refused, never moved -->
  <!-- pin: test/permission_forge/definitions/import_test.rb#all or nothing -->
  <!-- pin: test/permission_forge/definitions/import_test.rb#an import stores nothing the models refuse -->
  <!-- pin: test/permission_forge/definitions/import_test.rb#every row change writes the event the admin screens write, under one correlation id, with the actor and the reason; one summary event holds counts and the checksum and no value -->
  <!-- pin: test/permission_forge/definitions/import_test.rb#the holders of every changed set lose their cached permissions once, after the commit, and the result carries one outcome -->
  <!-- pin: test/permission_forge/definitions/import_test.rb#an unknown format_version is refused before anything is read -->
  <!-- pin: test/permission_forge/security/definitions_import_test.rb#a change to, under, or removing a record that is not editable refuses the whole import and names it; an unchanged one passes -->
  <!-- pin: test/permission_forge/security/definitions_import_test.rb#a file cannot unlock a record -->
  <!-- pin: test/permission_forge/security/definitions_import_test.rb#refused without a current tenant -->
  <!-- pin: test/permission_forge/security/definitions_import_test.rb#an import writes the current tenant only -->
  <!-- pin: test/permission_forge/security/definitions_import_test.rb#a uuid held by another tenant is refused as any taken uuid is: nothing of its row is named, changed or removed -->
  <!-- pin: test/permission_forge/definitions/table_prefix_test.rb#with a table prefix, an import writes the prefixed tables -->
  <!-- pin: test/permission_forge/definitions/import_race_test.rb#two imports of one file into a tenant with no group or set store every record once -->
  <!-- pin: test/permission_forge/definitions/import_test.rb#a value the model stores in another form plans as unchanged once stored: the second import writes nothing -->
  <!-- pin: test/permission_forge/definitions/import_test.rb#a row removed by another change between the plan and the write refuses the import as concurrent -->
  <!-- pin: test/permission_forge/security/definitions_import_test.rb#a tenant switched inside an import does not open the is_editable lock -->
- **`config.admin_rule_operators` chooses the operators the rule builder offers.** `nil` (the default) offers every
  operator, as before; an Array names the operators to offer (Strings or Symbols); a callable receives the controller
  and a read-only copy of the Resource, is asked once per request and answers `nil` or such an Array. The builder
  offers the listed operators the field takes and refuses a posted operator outside them, on create, on update and in
  the preview, with its own "Pick a condition from the list."; a request that posts no operator is read as `equal`, as
  before, and is refused when `equal` is not listed. A name that is no operator raises
  `PermissionForge::ConfigurationError` when the option is set, and a callable's answer of another kind raises it on
  the request. The Settings page shows the option under Record rules as default or custom, without calling it, and the
  install template names it ([Admin options](docs/admin-ui.md#admin-options)).
  <!-- pin: test/permission_forge/admin/rule_form_operators_test.rb#without the option the form offers every operator, and a user column its six -->
  <!-- pin: test/permission_forge/admin/rule_form_operators_test.rb#a list limits what is offered and what a save accepts -->
  <!-- pin: test/permission_forge/admin/rule_form_operators_test.rb#a callable is asked once per request, with the controller and the Resource -->
  <!-- pin: test/permission_forge/admin/rule_form_operators_test.rb#a user column offers the listed operators it takes, and none when the lists do not meet -->
  <!-- pin: test/permission_forge/admin/rule_form_operators_test.rb#a static list with an unknown name raises when set; a callable's answer that is no list of known names raises on the request -->
  <!-- pin: test/permission_forge/admin/rule_form_operators_test.rb#the Settings page shows the option as default or custom and never asks the callable -->
  <!-- pin: test/permission_forge/admin/rule_form_operators_test.rb#the install template names the option and leaves it unset -->
  <!-- pin: test/permission_forge/html/rule_builder_operators_test.rb#the select offers the listed operators on new, edit and refresh -->
  <!-- pin: test/permission_forge/html/rule_builder_operators_test.rb#a posted operator outside the list answers 422, stores no row and writes no change event, on create and on update -->
  <!-- pin: test/permission_forge/html/rule_builder_operators_test.rb#the preview fragment shows the operator error the save gives -->
  <!-- pin: test/permission_forge/html/rule_builder_operators_test.rb#a request without an operator is refused when equal is not offered -->
  <!-- pin: test/permission_forge/html/rule_preview_operators_property_test.rb#with a list configured, the preview says the first error the save would show, or none when the save goes through -->
- **Under that list a stored rule keeps its own operator**: it stays offered and selected, and the rule can be saved
  again with it (renamed, another value); a change to another operator outside the list is refused. A new rule starts
  on the first operator offered, a field that does not take the operator shown moves the builder to the first one it
  offers, and a field the list offers nothing for says so in the builder, whose save is then refused.
  <!-- pin: test/permission_forge/admin/rule_form_operators_test.rb#a stored rule keeps its operator while it is unchanged -->
  <!-- pin: test/permission_forge/html/rule_builder_operators_test.rb#a stored rule whose operator the list leaves out keeps it: offered, previewed and saved again -->
  <!-- pin: test/permission_forge/html/rule_builder_operators_test.rb#a new rule starts on the first offered operator -->
  <!-- pin: test/permission_forge/html/rule_builder_operators_test.rb#a refresh moves an operator the field does not offer to the first one it offers; a save and the preview refuse it -->
  <!-- pin: test/permission_forge/html/rule_builder_operators_test.rb#when nothing is offered for the field, the builder says so and the save is refused -->
- **The option shapes the rule builder only; it is not an authorization.** The JSON API, the on/off switch of a stored
  rule and Ruby calls take any operator, and no model validation reads the option. To refuse an operator, refuse it in
  `admin_change_authorization` and list the operators it allows in `admin_rule_operators`
  ([configuration.md](docs/configuration.md#admin_rule_operators)).
  <!-- pin: test/permission_forge/html/rule_builder_operators_test.rb#the API and the on/off switch take any operator: the option is the form's -->
- **`admin_change_authorization` and `admin_assignment_authorization` can say why they refuse.** In place of `false`
  a hook returns `PermissionForge.refusal(code, message: "…")`: the screens show the message as their alert and the
  API returns it as the 403's `messages`, in place of the generic sentence, and the refusal's event
  (`admin.auth_failed` / `api.auth_failed`) records the code as `refusal_code`; the message is never written to the
  audit log. The value is a frozen `PermissionForge::AuthorizationRefusal`: its code is a lower-case identifier of at
  most 64 characters, else nil; its message is one line of plain text of at most 300 characters, or nil when it is no
  String or has nothing to read (markup, an `html_safe` String too, is printed as text; line breaks, control characters
  and bidirectional formatting characters become spaces; a longer message is cut and ends in "…"). Building one never
  raises. A refusal with no usable message shows the generic sentence; one of several sets refused shows the first
  set's reason. Plain `false` and `nil` keep the generic sentence, the same 403 body and the same event data
  ([Configuration](docs/configuration.md#option-values-and-hooks)).
  <!-- pin: test/permission_forge/security/authorization_refusal_reason_test.rb#a refusal with a message: the screen shows it, nothing changes, one refusal event holds the code and not the message (the set editor's save) -->
  <!-- pin: test/permission_forge/security/authorization_refusal_reason_test.rb#a refusal with a message: the screen shows it, nothing changes, one refusal event holds the code and not the message (the Delete confirmation page) -->
  <!-- pin: test/permission_forge/security/authorization_refusal_reason_test.rb#a refusal with a message: the screen shows it, nothing changes, one refusal event holds the code and not the message (the review step) -->
  <!-- pin: test/permission_forge/security/authorization_refusal_reason_test.rb#a refusal with a message: the screen shows it, nothing changes, one refusal event holds the code and not the message (an assignment's removal) -->
  <!-- pin: test/permission_forge/security/authorization_refusal_reason_test.rb#a refusal with a message: the screen shows it, nothing changes, one refusal event holds the code and not the message (a bulk assignment) -->
  <!-- pin: test/permission_forge/security/authorization_refusal_reason_test.rb#a refusal with a message: the API returns it in the 403, nothing changes, one refusal event holds the code and not the message (an API update of a Permission Set) -->
  <!-- pin: test/permission_forge/security/authorization_refusal_reason_test.rb#a refusal with a message: the API returns it in the 403, nothing changes, one refusal event holds the code and not the message (an API assignment) -->
  <!-- pin: test/permission_forge/security/authorization_refusal_reason_test.rb#a refusal of several sets shows the reason of the first set refused, and assigns none -->
  <!-- pin: test/permission_forge/security/authorization_refusal_reason_test.rb#plain false and nil: the flash, the 403 body and the event data are what they were -->
  <!-- pin: test/permission_forge/security/authorization_refusal_reason_test.rb#a refusal without a usable code or message refuses with the generic sentence -->
  <!-- pin: test/permission_forge/security/authorization_refusal_reason_test.rb#a message with markup is printed as text in the toast, in a dialog fragment and in the JSON body -->
  <!-- pin: test/permission_forge/security/authorization_refusal_reason_test.rb#the longest message survives the redirect -->
  <!-- pin: test/permission_forge/authorization_refusal_test.rb#the value is frozen and holds a code and a message -->
  <!-- pin: test/permission_forge/authorization_refusal_test.rb#a code that is no short lower-case identifier is dropped -->
  <!-- pin: test/permission_forge/authorization_refusal_test.rb#a message is one plain line: markup stays text, an html_safe String loses its mark, line breaks and control characters become spaces, the length is capped -->
  <!-- pin: test/permission_forge/authorization_refusal_test.rb#a message that is no String, or blank, is dropped; one in another encoding is read as UTF-8 -->
  <!-- pin: test/permission_forge/authorization_refusal_test.rb#building one never raises -->
- **Every option that answers yes or no reads a refusal as no.** A refusal is truthy in Ruby: `api_auth`,
  `api_action_authorization`, `api_assignment_authorization`, `api_stats_authorization` and `user_active_check` read
  it as `false` (the API answers its own 401 or 403, the security audit counts the person as inactive), and the
  options that allow only on exactly `true` never allow on it. Every other truthy value still allows, a bare Symbol or String included:
  return the refusal, never its code.
  <!-- pin: test/permission_forge/security/authorization_refusal_reason_test.rb#a refusal object refuses in every option that answers yes or no -->
  <!-- pin: test/permission_forge/security/authorization_refusal_reason_test.rb#every hook option is classified: it answers yes or no, or it returns something else -->
  <!-- pin: test/permission_forge/security/authorization_refusal_reason_test.rb#a truthy answer that is no refusal still allows: true, 1, a String, a Symbol, a Hash -->
  <!-- pin: test/permission_forge/security/authorization_refusal_reason_test.rb#only a refusal refuses: an object that looks like one allows, a subclass refuses with its values read again -->
  <!-- pin: test/permission_forge/release_readiness/one_definition_guard_test.rb#one definition: a refusal is told from a yes in one place (HookAnswer) -->
- **`config.admin_change_authorization` can judge a change as it will be stored, under the save's lock.** A lambda
  (or any callable) that declares a fourth positional parameter, required or optional, is handed a
  `PermissionForge::PendingChange` with every question: `action`, `record`, `pending` (a read-only, frozen copy of the
  record as the save will store it; `nil` for a deletion), `changes` (every value the save changes, each a
  `PermissionForge::PendingChange::Entry` with `record`, `attribute`, `from` and `to`) and `locked?`. For a request
  that saves, in the admin screens and in the API, such a lambda is asked inside the save: in a transaction of its
  own, once the rows the request touches are locked (`SELECT … FOR UPDATE`, in one order: groups, sets, Resources,
  field rows, actions, record rules, custom permission rows, each by ascending id) and read again. Two saves of the
  same rows are then judged one after the other, so a rule such as "at most one active record rule per set" holds
  under concurrent requests. A refusal writes nothing, and its event is written once the transaction has ended. The
  confirmation pages and the review step ask it with nothing locked. A lambda with three parameters is asked as
  before, and with no hook set nothing extra runs. A callable that already declares an optional fourth parameter is
  asked this way from this release on ([configuration](docs/configuration.md#admin_change_authorization)).
  <!-- pin: test/permission_forge/html/change_authorization_pending_test.rb#a hook with four parameters is asked once per save, inside the save’s transaction, after the lock -->
  <!-- pin: test/permission_forge/html/change_authorization_pending_test.rb#permission_sets#apply: what the hook was shown is what was stored -->
  <!-- pin: test/permission_forge/html/change_authorization_pending_test.rb#a confirmation page and the review step ask without a lock, and the change says so -->
  <!-- pin: test/permission_forge/html/change_authorization_pending_test.rb#a refusal inside the transaction writes nothing, keeps a row the hook wrote and records one refusal event -->
  <!-- pin: test/permission_forge/html/change_authorization_pending_test.rb#~a three-parameter hook is asked as before -->
  <!-- pin: test/permission_forge/html/change_authorization_pending_test.rb#~a three-parameter hook's refusal is recorded from the request's records, as before -->
  <!-- pin: test/permission_forge/api/change_authorization_pending_api_test.rb#~a three-parameter hook's refusal is recorded from the request's records, as before -->
  <!-- pin: test/permission_forge/html/change_authorization_pending_test.rb#with no hook, a save opens no transaction and runs no query it did not run before -->
  <!-- pin: test/permission_forge/api/change_authorization_pending_api_test.rb#one operation shows the hook the same pending change in the screens and in the API -->
  <!-- pin: test/permission_forge/pending_change_test.rb#a callable opts in by a fourth positional parameter -->
  <!-- pin: test/permission_forge/pending_change_test.rb#a pending change is frozen; its copy is read-only and frozen -->
  <!-- pin: test/permission_forge/security/change_hook_concurrency_test.rb#two saves of one set at once are judged one after the other -->
  <!-- pin: test/permission_forge/security/change_hook_concurrency_test.rb#a group deletion beside a set move ends without a deadlock error -->
  <!-- pin: test/permission_forge/security/change_hook_concurrency_test.rb#with no hook, two Resource page saves at once: the second builds on what the first stored -->
  <!-- pin: test/permission_forge/html/change_authorization_pending_test.rb#~the change set is built inside its save, after the lock -->
  <!-- pin: test/permission_forge/html/change_authorization_pending_test.rb#a rule switched off meanwhile: the hook is shown, and the save stores, the switch of the stored value -->
  <!-- pin: test/permission_forge/html/change_authorization_pending_test.rb#the documented one-active-rule hook refuses a second active rule, created or switched on -->
  <!-- pin: test/permission_forge/api/change_authorization_pending_api_test.rb#~a hook with four parameters is asked inside the save, after the API's own checks -->
- **The Remove confirmation and the bulk revoke confirmation name the record rules a removal lifts.** The rules of
  all a person's granting sets apply together, so removing a set that carries a record rule lifts that rule for them.
  For a granting set with an active rule on an active Resource (the rules the editable lock reads when it decides
  that a set restricts its holders, whatever the Resource's View All), both confirmations list those rules, each with
  its Resource and once whatever the number of people, and say that a person another Permission Set still lets read
  those records will see the records the rules kept from them. Judged on the set, not per person. Nothing is listed
  for a Muting Permission Set, a set that is not active or a set without such a rule, nor on Remove for an assignment
  whose end date has passed (it applies nothing, and the lock reads its removal as no change); "Remove all access" and
  what a removal does are unchanged ([Admin UI](docs/admin-ui.md#changes-apply-immediately)).
  <!-- pin: test/permission_forge/html/remove_confirmation_lifted_rules_test.rb#removing a granting set with a rule in effect names the rule and its records -->
  <!-- pin: test/permission_forge/html/remove_confirmation_lifted_rules_test.rb#nothing extra without such a rule: no rule, an inactive rule, a rule on an inactive Resource, a Muting Permission Set, an inactive set -->
  <!-- pin: test/permission_forge/html/lifted_rules_boundaries_test.rb#a Muting Permission Set that stores an active rule on an active Resource names nothing -->
  <!-- pin: test/permission_forge/html/lifted_rules_boundaries_test.rb#an ended assignment of a locked set with a rule reaches the confirmation, which names no lifted rule -->
  <!-- pin: test/permission_forge/html/lifted_rules_boundaries_test.rb#an ended assignment of an unlocked set with a rule names no lifted rule (it applies nothing now) -->
  <!-- pin: test/permission_forge/html/lifted_rules_boundaries_test.rb#the list is the lock's own relation (a second reading, however spelled, is caught) -->
  <!-- pin: test/permission_forge/html/remove_confirmation_lifted_rules_test.rb#the bulk revoke confirmation names the same rules once, whatever the number of people -->
  <!-- pin: test/permission_forge/html/remove_confirmation_lifted_rules_test.rb#Remove all access says nothing about rules -->
  <!-- pin: test/support/decision_parity/lifted_rules.rb#the confirmation lists a rule exactly when the lock reads the set as restricting its holders -->

### Changed

- **A mask that a Muting Permission Set forces uses the `full` strategy, and a field row that does not mask no longer
  decides the strategy.** The strategy of a masked field is the first masking row's (sets in `created_at`, `id`
  order, rows within a set in id order), as before whenever every read-granting row masks. It used to be the first
  read-granting row's even when that row did not mask: an unmasked entry carried that row's stored strategy, and a
  mask a Muting Permission Set forced took it, so the person read the field in the strategy of a row that granted it
  unmasked, which could be weaker than the masking rows' strategy and changed when they left that row's set. Now an
  unmasked entry carries `mask_strategy: 'full'` in the permission hash (so `mask_strategy_for` answers `'full'` for an
  unmasked field), a forced mask is the full mask (`********`)
  whatever strategy the masking rows chose (a custom strategy of `config.custom_mask_strategies` is replaced too),
  and the admin's effective access shows the same (and credits the mute when it forced the mask or changed the
  strategy, a muting row with Edit and Mask included). Without a
  Muting Permission Set nobody reads a field differently. Hashes cached before the upgrade keep the earlier strategy
  until they are built again; `bin/rails permission_forge:cache:clear` applies the change at once. **No opt-out:**
  the stored strategy of a row that does not mask could weaken a forced mask, and made what a person reads depend on
  a set that restricts nothing.
  <!-- pin: test/permission_forge/services/field_permission_merger_test.rb#the style is the first masking row's, and a row that does not mask never decides it, in any order -->
  <!-- pin: test/permission_forge/services/field_permission_merger_test.rb#merges into the hash it is given: read and edit are OR-ed, the mask is AND-ed, an unmasked entry has the full style -->
  <!-- pin: test/permission_forge/services/field_permission_merger_test.rb#mute_row takes away what the muting row mutes and forces the mask in the full style -->
  <!-- pin: test/permission_forge/services/field_permission_merger_test.rb#the built-in strategies read the same without a forced mask, and the full mask under one -->
  <!-- pin: test/permission_forge/security/muted_mask_style_test.rb#masked rows of several sets, a mute on masked rows and a mute with no masking row: nobody reads a weaker style -->
  <!-- pin: test/permission_forge/security/muted_mask_style_test.rb#a mask a Muting set forces replaces a custom strategy too, whatever it shows -->
  <!-- pin: test/permission_forge/security/locked_rule_set_holders_test.rb#a locked set whose rows only grant lets its holders go, and a mask a Muting set forces stays the full mask -->
  <!-- pin: test/permission_forge/html/admin_view_models_test.rb#every WHY level word equals the level the hash entry gives, for every state -->

### Security

- **A locked granting Permission Set that restricts its holders keeps them both ways.** Removing a holder from a
  locked granting set, or ending their assignment sooner, counted as narrowing, but it gave them what the set kept
  from them whenever another set of theirs, a declared extra field's implicit grant or `unconfigured_field_strategy`
  gave more. A set restricts its holders when an active Resource of it has an active record rule (whatever that
  row's View All, which a Muting Permission Set can take away: the rules of all a person's granting sets apply
  together); an active field row that hides its field or masks it, in any strategy; an active read-only field row on
  a declared extra field (a column the model also declares included), on a name that is not a column of the model,
  or on a column whose variant is a declared extra field (a row takes the place of the field's implicit read and
  edit); on a class that shares its table with other classes (a single-table-inheritance subclass, or a class whose
  own table has its inheritance column, told from the model whether or not a subclass is loaded), no Read, no Edit,
  or an active read-only row on any column, Rails' timestamps included (such a class is readable only when every
  Resource along its chain grants Read, a declared extra field of it is editable only when every one grants Edit,
  and any other field only when every row that configures it grants edit); on a single-table-inheritance subclass,
  flags that grant less than every action (Read, Create, Edit and Delete: a subclass answers with its own Resource's
  flags), or an active Resource of a Muting Permission Set that names the subclass or a class between it and its
  base (a mute takes away only from an entry the person has, so the set's row can be the one it acts on); and, under
  an `unconfigured_field_strategy` other than `:block`, an active Resource of a Muting Permission Set with the
  Resource's name (for a subclass, the name of any class along its chain). A Resource whose name is no model counts
  when it grants less than every action or has a read-only row. Any other read-only row on a column does not count:
  the locked sets `Resource.grant_full_access!` makes for models that share no table still let their holders go,
  while one made for a single-table-inheritance class with Rails' timestamps keeps them (it writes the timestamps
  read-only, and along the chain those rows win). On a set that restricts its holders the lock now refuses these
  changes as widening, in the admin screens (Remove, bulk revoke, Undo of an assign, any end date change: refused
  with their own message and no longer offered) and the JSON API: `DELETE …/users/:uuid` and bulk `revoke` now
  answer 403 where they answered 200, with the admin's sentence for the refusal, each recorded as
  `admin.lock_refused`. The API's other refusals of a holder change on a locked set carry the admin's sentences too
  (assigning to a locked granting set, removing from a locked Muting Permission Set), where they answered "This
  record is not editable". Removing an assignment whose end date has passed is no change (it applies nothing): the
  admin's single Remove and the API's `DELETE …/users/:uuid` let it go, while bulk revoke (admin and API) and Undo
  of an assign still refuse it on such a set. Neither the admin nor the API can unlock a set (unlocking is
  `is_editable = true` in code). What still takes a holder out: the admin's "Remove all access", consent withdrawal,
  erasure, `PermissionSetUser#destroy` in code, and an end date that passes. Other locked sets, and unlocked sets,
  behave as before.
  <!-- pin: test/permission_forge/security/locked_rule_set_holders_test.rb#every way to hold a locked rule set less is refused, and the person reads the same rows after -->
  <!-- pin: test/permission_forge/security/locked_rule_set_holders_test.rb#the same changes pass on a locked granting set with no rule, an inactive rule or a rule on an inactive Resource -->
  <!-- pin: test/permission_forge/security/locked_rule_set_holders_test.rb#a locked rule in an unlocked set does not freeze the set's holders -->
  <!-- pin: test/permission_forge/security/locked_rule_set_holders_test.rb#a locked set whose row has View All still keeps its holders when a Muting set takes View All away -->
  <!-- pin: test/permission_forge/admin/editable_lock_test.rb#widens_access? counts holding a granting set less as widening only when the set restricts its holders -->
  <!-- pin: test/permission_forge/admin/editable_lock_test.rb#widening_lock asks about rules only for a locked granting set held less -->
  <!-- pin: test/permission_forge/admin/editable_lock_test.rb#a removal is judged by whether the assignment has ended, whatever end dates come with it -->
  <!-- pin: test/permission_forge/html/locked_pages_test.rb#a locked granting set with an active record rule: its holders are frozen both ways -->
  <!-- pin: test/permission_forge/html/locked_pages_test.rb#a set's Assignments tab asks about its rules once, however many holders it lists -->
  <!-- pin: test/permission_forge/security/locked_rule_set_holders_test.rb#a locked set that hides a declared extra field keeps its holders, and the field stays hidden -->
  <!-- pin: test/permission_forge/security/locked_rule_set_holders_test.rb#a locked set whose masked field decides the mask strategy keeps its holders -->
  <!-- pin: test/permission_forge/security/locked_rule_set_holders_test.rb#a locked set that makes a declared extra field read-only keeps its holders -->
  <!-- pin: test/permission_forge/security/locked_rule_set_holders_test.rb#a locked set whose field rows only grant, or whose hiding row is inactive or on an inactive Resource, lets its holders go -->
  <!-- pin: test/permission_forge/security/locked_rule_set_holders_test.rb#a locked set whose row on a single-table subclass grants less than every action keeps its holders, one with every action does not -->
  <!-- pin: test/permission_forge/security/locked_rule_set_holders_test.rb#a locked set made with Resource.grant_full_access! lets its holders go -->
  <!-- pin: test/permission_forge/admin/holder_restriction_test.rb#a field row restricts its holders when it hides or masks the field, or makes a field the model has no column for read-only -->
  <!-- pin: test/permission_forge/admin/holder_restriction_test.rb#a Resource row on a single-table subclass restricts its holders when it grants less than every action -->
  <!-- pin: test/permission_forge/admin/holder_restriction_test.rb#three statements at most: the models are asked only when the first finds nothing, a mute below a base only for a subclass -->
  <!-- pin: test/permission_forge/admin/holder_restriction_test.rb#the rules and field rows are read for the set's own Resources only -->
  <!-- pin: test/permission_forge/admin/holder_restriction_test.rb#a Resource on a class that shares its table restricts its holders without Read or Edit or with a read-only row on a column -->
  <!-- pin: test/permission_forge/admin/holder_restriction_test.rb#a Resource on a single-table subclass that grants every action restricts its holders while a Muting set names the subclass -->
  <!-- pin: test/permission_forge/admin/holder_restriction_test.rb#under a strategy that reads a field with no row, a Resource restricts its holders while a Muting set names its class -->
  <!-- pin: test/permission_forge/admin/holder_restriction_test.rb#a class whose table has its inheritance column counts with no subclass loaded, a set grant_full_access! makes for it included -->
  <!-- pin: test/permission_forge/security/locked_rule_set_holders_test.rb#a locked set on a class that shares its table keeps its holders where its row closes what another set opens on the subclass -->
  <!-- pin: test/permission_forge/security/locked_rule_set_holders_test.rb#a locked set made with Resource.grant_full_access! on a class that shares its table keeps its holders, its timestamps read-only -->
  <!-- pin: test/permission_forge/security/locked_rule_set_holders_test.rb#a locked set on a single-table subclass that grants every action keeps its holders while a Muting set names the subclass -->
  <!-- pin: test/permission_forge/security/locked_rule_set_holders_test.rb#under a strategy that reads a field with no row, a locked set keeps its holders while a Muting set names its model -->
  <!-- pin: test/permission_forge/security/locked_rule_set_holders_test.rb#an ended assignment of a locked rule set can be removed, and the person reads the same rows -->
  <!-- pin: test/permission_forge/security/locked_rule_set_holders_test.rb#the refusal names the frozen holders in en, sq and mk, and the flash and the API show it -->
  <!-- pin: test/permission_forge/security/locked_rule_set_holders_test.rb#the API refuses an assignment to a locked granting set with the granting sentence -->
  <!-- pin: test/permission_forge/security/locked_rule_set_holders_test.rb#the API refuses a removal from a locked Muting Permission Set with the muting sentence -->
  <!-- pin: test/permission_forge/security/locked_rule_set_holders_test.rb#bulk revoke refuses an ended assignment of a locked rule set, in the admin and the API -->
- **"Remove all access" is all or nothing.** It still removes every granting assignment of the person, a locked set
  that restricts its holders included, and keeps locked Muting Permission Sets, but now in one transaction: a failure
  half-way removed some sets and left others, which could give a person back what such a set kept from them while a
  grant stayed.
  <!-- pin: test/permission_forge/security/locked_rule_set_holders_test.rb#Remove all access is all or nothing -->
  <!-- pin: test/permission_forge/security/locked_rule_set_holders_test.rb#Remove all access removes the locked rule set with every other granting set and keeps a locked Muting Permission Set -->
  <!-- pin: test/permission_forge/security/locked_rule_set_holders_test.rb#Remove all access removes a locked set that hides or masks a field with every other granting set -->

## [0.16.0] - 2026-12-16

### Added

- **Custom permissions can be declared: permissions that belong to no model.** `config.custom_permission
  'reports.sales_dashboard.view', label:, description:, category:` in the initializer (an engine's too: declarations
  accumulate; an identical re-declaration is no change). A key is two or more dot-separated lower-case ASCII segments,
  at most 100 characters, with no `label` or `description` segment after the first; a malformed key, a key declared
  again with other arguments, or a label, description or category that is not a String raises
  `PermissionForge::ConfigurationError` at boot. Declarations are code, not settings: `PermissionForge.reset!` keeps
  them and `PermissionForge.reset_custom_permissions!` forgets them ([Custom Permissions](docs/custom-permissions.md)).
  <!-- pin: test/permission_forge/custom_permissions_test.rb#a dotted lower-case key is declared and returned as an entry -->
  <!-- pin: test/permission_forge/custom_permissions_test.rb#a key of 100 characters is declared, one of 101 is refused -->
  <!-- pin: test/permission_forge/custom_permissions_test.rb#a single segment is refused: the namespace is required -->
  <!-- pin: test/permission_forge/custom_permissions_test.rb#a key declared again with other arguments is refused and the first declaration stays -->
  <!-- pin: test/permission_forge/custom_permissions_test.rb#an identical declaration is no change, as a to_prepare block that runs again -->
  <!-- pin: test/permission_forge/custom_permissions_test.rb#a label or description segment after the first is refused: it would take another key's translation -->
  <!-- pin: test/permission_forge/custom_permissions_test.rb#key? answers false, never raises, for invalid or non-ASCII encodings -->
  <!-- pin: test/permission_forge/custom_permissions_test.rb#a label, description or category that is not a String is refused at declaration -->
  <!-- pin: test/permission_forge/custom_permissions_test.rb#PermissionForge.reset! keeps the declarations; reset_custom_permissions! forgets them -->
  <!-- pin: test/permission_forge/custom_permissions_test.rb#concurrent declarations of different keys are all kept -->
  <!-- pin: test/permission_forge/custom_permissions_test.rb#declarations accumulate across configure blocks, as an engine and the app each declare theirs -->
  <!-- pin: test/permission_forge/custom_permissions_test.rb#declaring and reading need no model: the gem alone, outside a Rails application -->
- **`PermissionForge.custom_permissions` reads what was declared**: a frozen, read-only registry in declaration order
  (`declared?`, `fetch`, `each` / `to_a`, `keys`, `by_category`) of frozen entries (`key`, `label`, `description`,
  `category`). `fetch` raises the new `PermissionForge::UnknownCustomPermissionError` (an `ArgumentError`) for a key
  nobody declared. `label` and `description` read the application's translation first
  (`permission_forge.custom_permissions.<key>.label` / `.description`), then the declared text; a label falls back to
  the key; only a String counts as a translation, and a missing one never raises. Every text is a plain frozen String,
  never `html_safe`; `to_h` answers the resolved label and description. Neither an entry nor a registry can be
  marshaled.
  <!-- pin: test/permission_forge/custom_permissions_test.rb#the registry and its entries are frozen and read-only -->
  <!-- pin: test/permission_forge/custom_permissions_test.rb#by_category groups in the order each category was first declared, nil for none -->
  <!-- pin: test/permission_forge/custom_permissions_test.rb#fetch of a key nobody declared raises UnknownCustomPermissionError, an ArgumentError -->
  <!-- pin: test/permission_forge/custom_permissions_test.rb#the host's translation wins over the declared label and description, per locale -->
  <!-- pin: test/permission_forge/custom_permissions_test.rb#an html_safe label, description or category comes back a plain String, never html_safe -->
  <!-- pin: test/permission_forge/custom_permissions_test.rb#to_h answers the label and description as resolved for the locale -->
  <!-- pin: test/permission_forge/custom_permissions_test.rb#a Symbol, a Proc or a reserved-key text in the locale is no translation and never raises -->
  <!-- pin: test/permission_forge/custom_permissions_test.rb#a registry refuses an unbuilt, subclassed or non-Entry element -->
  <!-- pin: test/permission_forge/custom_permissions_test.rb#a registry refuses a forged entry: allocate, instance variables and freeze -->
  <!-- pin: test/permission_forge/custom_permissions_test.rb#a registry refuses an entry loaded from YAML and frozen -->
  <!-- pin: test/permission_forge/custom_permissions_test.rb#a String subclass with a hostile to_s or inspect never makes a check raise -->
  <!-- pin: test/permission_forge/custom_permissions_test.rb#an entry or a registry cannot be marshaled -->
  <!-- pin: test/permission_forge/custom_permissions_test.rb#any object asked about answers, a BasicObject included -->
- **`config.unknown_custom_permission_strategy`** (`:raise`, the default, or `:deny`), validated like the other
  strategy options: what a check of a key nobody declared does (`:raise` raises
  `PermissionForge::UnknownCustomPermissionError`; `:deny` answers `false` and logs the warning
  `unknown_custom_permission`). It has a row in the admin's Settings page, in a new "Custom permissions" section.
  <!-- pin: test/permission_forge/custom_permissions_test.rb#unknown_custom_permission_strategy is :raise by default, takes :deny and refuses anything else -->
- **A Permission Set can hold custom permissions.** A new table,
  `permission_set_custom_permissions` (prefixed; `uuid`, `permission_set_id`, `key`, `is_active`, the tenant column,
  `created_by_id` / `updated_by_id`), and its model `PermissionForge::PermissionSetCustomPermission`, read through
  `set.custom_permissions`. One row per set and key (unique index `idx_pf_pset_custom_perms_unique`); the key must be
  declared when the row is created; the key, the set and the tenant never change afterwards (read-only attributes:
  `update_attribute` and `update_columns` raise, an assignment raises with
  Active Record's `raise_on_assign_to_attr_readonly` on, the default from `load_defaults 7.1`, and a save that
  changes one is refused either way); the row's tenant is its set's, and a create past the
  validations (`save(validate: false)`) is still refused for an undeclared key or another tenant's set, checked
  against the set as stored (a set whose tenant was changed in memory only does not pass). A grant of another tenant
  than its set, written by SQL, grants nothing, such a mute still mutes, and the security audit reports both
  (`custom_permission_tenant_mismatch`, Medium); only the copy services can mark a row as a copy (`pf_copy_of` is
  private); `undeclared_rows` matches keys exactly (binary on MySQL); declaring a removed key again brings its orphan rows back, so the
  docs say to delete them first. A row whose key is no longer declared stays loadable, can be switched off, destroyed and copied, and the
  security audit reports it (`undeclared_custom_permissions`, Low or Info). Every change is an audit event
  (`permission_set_custom_permission.created` / `.updated` / `.destroyed`, sentences in en, sq and mk) and
  invalidates the set's holders; destroying a set destroys its rows, copying a set copies them, and the editable lock
  covers them. The install migration creates the table; an existing install runs
  `bin/rails generate permission_forge:upgrade --skip` and migrates (a guarded, irreversible migration: see the
  [migration guide](docs/migration-guide.md#upgrading-to-016-custom-permission-storage)). Until it has run the gem
  works without the table (`PermissionSetCustomPermission.table?`).
  <!-- pin: test/permission_forge/models/permission_set_custom_permission_test.rb#a declared key is stored, active, with a uuid and the tenant of its set -->
  <!-- pin: test/permission_forge/models/permission_set_custom_permission_test.rb#a well-formed key nobody declared is refused on create -->
  <!-- pin: test/permission_forge/models/permission_set_custom_permission_test.rb#an orphan (its key no longer declared) stays loadable, can be switched off and removed -->
  <!-- pin: test/permission_forge/models/permission_set_custom_permission_test.rb#the key cannot change once stored -->
  <!-- pin: test/permission_forge/models/permission_set_custom_permission_test.rb#the Permission Set cannot change once stored -->
  <!-- pin: test/permission_forge/models/permission_set_custom_permission_test.rb#the tenant column is fixed with the row -->
  <!-- pin: test/permission_forge/models/permission_set_custom_permission_test.rb#a row of another tenant than its set is refused -->
  <!-- pin: test/permission_forge/models/permission_set_custom_permission_test.rb#a duplicate written past the validation hits the unique index, answered as the validation -->
  <!-- pin: test/permission_forge/models/permission_set_custom_permission_fixed_test.rb#update_attribute cannot change the key -->
  <!-- pin: test/permission_forge/models/permission_set_custom_permission_fixed_test.rb#update_attribute cannot move a row into another set, a locked one included -->
  <!-- pin: test/permission_forge/models/permission_set_custom_permission_fixed_test.rb#update_columns raises for the key, the set and the tenant column -->
  <!-- pin: test/permission_forge/models/permission_set_custom_permission_fixed_test.rb#save(validate: false) never creates a row with a key nobody declared -->
  <!-- pin: test/permission_forge/models/permission_set_custom_permission_fixed_test.rb#save(validate: false) never creates a row for another tenant's set -->
  <!-- pin: test/permission_forge/models/permission_set_custom_permission_fixed_test.rb#update_attribute cannot move a row to another tenant's set -->
  <!-- pin: test/permission_forge/models/permission_set_custom_permission_fixed_test.rb#a row of another tenant than its set, written past the model, grants nobody and the audit reports it -->
  <!-- pin: test/permission_forge/models/permission_set_custom_permission_fixed_test.rb#a dup of an orphan is checked like a new row: it cannot carry the undeclared key into a set -->
  <!-- pin: test/permission_forge/models/permission_set_custom_permission_fixed_test.rb#undeclared_rows is one query, the declared keys excluded, and chains with includes -->
  <!-- pin: test/permission_forge/models/permission_set_custom_permission_fixed_test.rb#a mute of another tenant than its set, written past the model, still mutes; such a grant does not grant -->
  <!-- pin: test/permission_forge/models/permission_set_custom_permission_fixed_test.rb#save(validate: false) checks the set as stored, not a target whose tenant was changed in memory -->
  <!-- pin: test/permission_forge/models/permission_set_custom_permission_fixed_test.rb#only the copy services can mark a row as a copy: pf_copy_of is private -->
  <!-- pin: test/permission_forge/models/permission_set_custom_permission_fixed_test.rb#undeclared_rows matches a key exactly: a case variant of a declared key stored past the model is undeclared -->
  <!-- pin: test/permission_forge/models/permission_set_custom_permission_test.rb#destroying a Permission Set destroys its custom permissions, an event each -->
  <!-- pin: test/permission_forge/models/permission_set_custom_permission_test.rb#a row of a locked Permission Set is locked: no add, edit or delete is offered -->
  <!-- pin: test/permission_forge/models/permission_set_custom_permission_test.rb#a change invalidates the cached permissions of the holders after the commit -->
  <!-- pin: test/permission_forge/services/custom_permission_storage_test.rb#a copy of a Permission Set holds its custom permissions, inactive ones and orphans included -->
  <!-- pin: test/permission_forge/services/custom_permission_storage_test.rb#create, update and destroy each record a change event naming the set and the key -->
  <!-- pin: test/permission_forge/services/custom_permission_storage_test.rb#the events read as sentences in every locale, naming the key and the set -->
  <!-- pin: test/permission_forge/services/custom_permission_storage_test.rb#an erasure keeps the rows a person created and their ids on them -->
  <!-- pin: test/permission_forge/services/custom_permission_storage_test.rb#the audit lists the rows whose key nobody declares; Low while one grants, Info otherwise -->
  <!-- pin: test/permission_forge/services/custom_permission_storage_test.rb#without the table, destroying, copying, erasing and auditing still work -->
  <!-- pin: test/permission_forge/generators/custom_permissions_migration_test.rb#upgrade migration twice is a no-op -->
  <!-- pin: test/permission_forge/generators/custom_permissions_migration_test.rb#upgrade migration copies the key types the install uses -->
  <!-- pin: test/permission_forge/generators/custom_permissions_migration_test.rb#upgrade down refuses to drop the table -->
  <!-- pin: test/permission_forge/release_readiness/permission_model_registration_test.rb#every model that regenerates permissions is placed under the editable lock -->
  <!-- pin: test/permission_forge/release_readiness/permission_model_registration_test.rb#every model that regenerates permissions names its Permission Set in the audit log -->
- **Custom permissions are checked: `user.custom_permission?(key)` and `PermissionForge.custom_permission?(user, key)`.**
  A person holds a key when an active row with it sits on an active granting set they hold and no active muting set
  they hold has one (mute wins). The sets are chosen as for every other check, so activation conditions,
  `conditional_sets_strict_mode`, expiring assignments and switched-off sets apply. Only a declared key grants (an
  orphan row never does); only an exact `true` grants; a `nil` user holds none whatever `nil_user_strategy` says; an
  administrator gets no bypass. The rows are read with the rest of the hash, in one indexed query (none when nothing
  is declared; on PostgreSQL inside an open transaction, plus a SAVEPOINT / RELEASE pair, so a failed read leaves
  that transaction usable), through a connection taken for the read only (it works under
  `ActiveRecord.permanent_connection_checkout = :disallowed`, as the security audit's tenant check does), and a check reads the user instance's memo: no query and no cache read. When the rows cannot be read
  (the migration has not run, or the query fails) every custom permission is denied, the warning
  `custom_permissions_unreadable` is logged, the build does not raise, and that hash is cached for at most
  `PermissionHashBuilder::CUSTOM_PERMISSIONS_RETRY` (60) seconds. `Admin::EffectiveAccess#custom_permissions` says
  the same, with the sets that grant and block each key
  ([Checking](docs/custom-permissions.md#checking)).
  <!-- pin: test/permission_forge/services/custom_permission_checks_test.rb#a granting set holding an active row grants the key; nothing else is granted -->
  <!-- pin: test/permission_forge/services/custom_permission_checks_test.rb#a muting set holding the key takes it away, whichever set is older -->
  <!-- pin: test/permission_forge/services/custom_permission_checks_test.rb#an inactive row, an inactive muting row and an inactive set grant or mute nothing -->
  <!-- pin: test/permission_forge/services/custom_permission_checks_test.rb#an expired assignment grants nothing -->
  <!-- pin: test/permission_forge/services/custom_permission_checks_test.rb#an orphan (its key no longer declared) never enters the hash -->
  <!-- pin: test/permission_forge/services/custom_permission_checks_test.rb#a conditional granting set grants only in a context that passes its condition -->
  <!-- pin: test/permission_forge/services/custom_permission_checks_test.rb#a conditional muting set mutes only where its condition passes -->
  <!-- pin: test/permission_forge/services/custom_permission_checks_test.rb#strict mode: no request context grants nothing conditional and applies every conditional mute -->
  <!-- pin: test/permission_forge/services/custom_permission_checks_test.rb#without the table every custom permission is denied, with a warning, and the rest of the hash is built -->
  <!-- pin: test/permission_forge/services/custom_permission_checks_test.rb#a query that raises denies every custom permission, the grants too, and never raises out of the build -->
  <!-- pin: test/permission_forge/services/custom_permission_checks_test.rb#nobody holds nothing, whatever nil_user_strategy says -->
  <!-- pin: test/permission_forge/services/custom_permission_checks_test.rb#only an exact true grants -->
  <!-- pin: test/permission_forge/services/custom_permission_checks_test.rb#an administrator holds a key like anyone else -->
  <!-- pin: test/permission_forge/services/custom_permission_checks_test.rb#:raise (the default) raises for a key nobody declared, for nobody too -->
  <!-- pin: test/permission_forge/services/custom_permission_checks_test.rb#:deny answers false for a key nobody declared, with a warning, and runs no query -->
  <!-- pin: test/permission_forge/services/custom_permission_checks_test.rb#checks on a loaded user run no query and ask no store -->
  <!-- pin: test/permission_forge/services/custom_permission_checks_test.rb#creating, switching off and destroying a row reach every holder -->
  <!-- pin: test/permission_forge/services/custom_permission_checks_test.rb#effective access says what the hash holds, with the sets that grant and block -->
  <!-- pin: test/permission_forge/services/custom_permission_checks_test.rb#with nothing declared the build reads no custom permission row -->
  <!-- pin: test/permission_forge/services/custom_permission_checks_test.rb#a declared key costs one query per rebuild, whatever the number of rows -->
  <!-- pin: test/permission_forge/services/custom_permission_checks_test.rb#on PostgreSQL a server error in the read leaves the open transaction usable -->
  <!-- pin: test/permission_forge/services/custom_permission_checks_test.rb#PermissionForge.custom_permission? answers true or false only, whatever a host user object returns -->
  <!-- pin: test/permission_forge/schema_read_connection_test.rb#a custom permission is read, and the audit checks its rows, where the deprecated connection reader raises -->
- **`require_custom_permission` guards a controller with no model behind it.** `include
  PermissionForge::Concerns::CustomPermissionGuard` and declare `require_custom_permission 'reports.sales_dashboard.view',
  only: / except:`; every declaration that covers an action must be held. The key is checked when the controller
  loads: a malformed key raises `ArgumentError`, a key nobody declared raises `UnknownCustomPermissionError` under
  `unknown_custom_permission_strategy = :raise` (under `:deny` each request is refused with a warning). A refusal raises
  the existing `ActionNotAuthorizedError` with `reason: :custom_permission_denied` and the new reader
  `custom_permission` (the key), and is stored as `action.denied` (`via: custom_permission_guard`,
  `data.custom_permission`, no model); nobody signed in is refused with `reason: :nil_user_denied`, as by the action
  guard, whatever `nil_user_strategy` says. Subclasses
  inherit the declarations. An `only:` / `except:` naming an action the controller lacks raises under
  `raise_on_missing_callback_actions` and otherwise covers every action (never leaves one open). The view helper `custom_permission?(key)` (`PermissionForge::CustomPermissionHelper`)
  answers the same decision, and `PermissionForge::CustomPermissions::Guard.call` the full one
  ([Guarding a controller](docs/custom-permissions.md#guarding-a-controller)).
  <!-- pin: test/permission_forge/controller_actions/custom_permission_guard_test.rb#a holder of the key runs the action -->
  <!-- pin: test/permission_forge/controller_actions/custom_permission_guard_test.rb#a person without the key is refused with :custom_permission_denied and the key -->
  <!-- pin: test/permission_forge/controller_actions/custom_permission_guard_test.rb#nobody signed in is refused, whatever nil_user_strategy and action_guard_nil_user_strategy say -->
  <!-- pin: test/permission_forge/controller_actions/custom_permission_guard_test.rb#an only: naming an action the controller lacks raises under raise_on_missing_callback_actions -->
  <!-- pin: test/permission_forge/controller_actions/custom_permission_guard_test.rb#without that setting, an only: naming an action the controller lacks covers every action: refused, never open -->
  <!-- pin: test/permission_forge/controller_actions/custom_permission_guard_test.rb#every declaration that covers the action must be held -->
  <!-- pin: test/permission_forge/controller_actions/custom_permission_guard_test.rb#a key nobody declared raises when the controller loads, under :raise -->
  <!-- pin: test/permission_forge/controller_actions/custom_permission_guard_test.rb#a malformed key raises ArgumentError when the controller loads, under either strategy -->
  <!-- pin: test/permission_forge/controller_actions/custom_permission_guard_test.rb#only: covers the named actions alone -->
  <!-- pin: test/permission_forge/controller_actions/custom_permission_guard_test.rb#except: covers every action but the named ones -->
  <!-- pin: test/permission_forge/controller_actions/custom_permission_guard_test.rb#a subclass inherits the declarations and adds its own, for itself only -->
  <!-- pin: test/permission_forge/controller_actions/custom_permission_guard_test.rb#a refusal is stored as action.denied (custom_permission_denied) naming the key -->
  <!-- pin: test/permission_forge/controller_actions/custom_permission_guard_test.rb#the refusal reads as a sentence naming the key in every locale -->
  <!-- pin: test/permission_forge/controller_actions/custom_permission_guard_test.rb#the view helper answers what the guard would, the bypass included -->
  <!-- pin: test/permission_forge/controller_actions/custom_permission_guard_test.rb#a request is refused (403) without the key and answered with it; a skipped action runs -->
- **`config.custom_permission_guard_bypass`**, `nil` (off) by default: a lambda `(user, controller, key)` whose exact
  `true` lets a signed-in person past `require_custom_permission` (published as `rule.bypassed`, `guard_bypass`). The
  action guard's `action_guard_bypass` is not asked for custom permissions. It has a row in the admin's Settings page.
  <!-- pin: test/permission_forge/controller_actions/custom_permission_guard_test.rb#action_guard_bypass does not reach the custom permission guard -->
  <!-- pin: test/permission_forge/controller_actions/custom_permission_guard_test.rb#custom_permission_guard_bypass is off by default and lets the chosen people through when set -->
  <!-- pin: test/permission_forge/controller_actions/custom_permission_guard_test.rb#a bypass that raises counts as no bypass and is logged -->

- **A set's Custom permissions tab grants or takes away each declared key, and removes rows of keys nobody
  declares.** One switch per key, saved with "Review and save" (a new `Admin::ChangeSet` part,
  `custom_permissions: { key => "1" | "0" }`): on adds a row when the set has none, off switches the row off. Rows of
  keys nobody declares (orphans) are listed apart: the switches never change them, and ticking Remove on one deletes
  it (`remove_custom_permissions: { key => "1" }`). A locked set shows the switches and Remove disabled and changes
  nothing; without the table the tab says how to upgrade. `admin_change_authorization` is asked `:update` of the
  set, then `:toggle` of each row switched, `:create` of a frozen copy of each row added and `:destroy` of each
  orphan row removed (the stored row). `bin/rails permission_forge:custom_permissions:purge_orphans` removes every
  orphan at once: a dry run that lists the rows and the count unless `DRY_RUN=false`, tenant-aware, idempotent,
  never a declared key's row, and refused (exit 1, nothing removed) when nothing is declared at all unless
  `FORCE=true`. Each row removed writes `permission_set_custom_permission.destroyed`; the task's run writes one
  `cleanup.orphan_custom_permissions` (`Services::OrphanCustomPermissionPurger`). The Home card links to the tab and
  names both ways ([In the admin](docs/custom-permissions.md#in-the-admin)).
  <!-- pin: test/permission_forge/html/custom_permissions_admin_test.rb#the tab lists every declared key as a switch of the set form, on where the set holds an active row -->
  <!-- pin: test/permission_forge/html/custom_permissions_admin_test.rb#Review and save lists the switches, and saving creates or switches the rows -->
  <!-- pin: test/permission_forge/html/custom_permissions_admin_test.rb#a locked set shows the switches disabled and changes nothing -->
  <!-- pin: test/permission_forge/html/custom_permissions_admin_test.rb#rows nobody declares are listed apart and never changed by the switches -->
  <!-- pin: test/permission_forge/html/custom_permissions_admin_test.rb#without the table the tab shows a notice and the switches change nothing -->
  <!-- pin: test/permission_forge/html/change_authorization_test.rb#a custom permission switched in the set editor asks :toggle of its row; a new one :create of a frozen copy -->
  <!-- pin: test/permission_forge/html/change_authorization_test.rb#a refused custom permission :create or :toggle changes no row -->
  <!-- pin: test/permission_forge/html/custom_permissions_admin_test.rb#Review and save lists a removed orphan row, and saving removes it with its destroy event -->
  <!-- pin: test/permission_forge/html/custom_permissions_admin_test.rb#a declared key’s row is never removed, nor a row of a locked set -->
  <!-- pin: test/permission_forge/html/change_authorization_test.rb#an orphan custom permission row removed in the set editor asks :destroy of the stored row; a refusal keeps it -->
  <!-- pin: test/permission_forge/tasks/purge_orphan_custom_permissions_task_test.rb#by default a dry run: lists each orphan row and the count, removes nothing, writes no event -->
  <!-- pin: test/permission_forge/tasks/purge_orphan_custom_permissions_task_test.rb#DRY_RUN=false removes the orphan rows only, each through the model with its event, then one summary -->
  <!-- pin: test/permission_forge/tasks/purge_orphan_custom_permissions_task_test.rb#with nothing declared a real run is refused and removes nothing, unless FORCE=true -->
  <!-- pin: test/permission_forge/tasks/purge_orphan_custom_permissions_task_test.rb#a second run finds nothing and writes nothing: the purge is idempotent -->
  <!-- pin: test/permission_forge/tasks/purge_orphan_custom_permissions_task_test.rb#a declared key is never removed, also one declared again after the run listed its row -->
  <!-- pin: test/permission_forge/tasks/purge_orphan_custom_permissions_task_test.rb#with a tenant current, only that tenant’s orphan rows; with none, every tenant’s -->
- **Custom permissions over the JSON API.** `GET …/api/custom_permission_keys` lists the declared keys (key, label,
  description, category), paged; `GET`, `POST`, `PATCH` and `DELETE …/api/permission_sets/:id/custom_permissions`
  list, add, switch and remove a set's rows (`{ "permission_set_custom_permission": { "key": …, "is_active": … } }`,
  each attribute in its shape; an update changes `is_active` only, another `key` is a 422: a row's key and set never
  change). Writes go through `api_action_authorization`, the editable lock and `admin_change_authorization`
  (`:create` with a frozen copy; `:update`, then `:toggle`, and `:destroy` with the stored row); 503 while the table
  is missing. The rows
  serialize as `permission_set_custom_permission` (`api_serializer_overrides` takes that key)
  ([Custom Permissions](docs/admin-api.md#custom-permissions-nested-under-permission-set)).
  <!-- pin: test/permission_forge/api/permission_set_custom_permissions_controller_test.rb#POST create adds a declared key and the holder holds it at once -->
  <!-- pin: test/permission_forge/api/permission_set_custom_permissions_controller_test.rb#POST create refuses a key nobody declares, a malformed one and a second row of a key, each a 422 -->
  <!-- pin: test/permission_forge/api/permission_set_custom_permissions_controller_test.rb#POST create reads each attribute in its shape: a list, an object or a number is a 422 keyed by it -->
  <!-- pin: test/permission_forge/api/permission_set_custom_permissions_controller_test.rb#DELETE destroy removes the row and the holder no longer holds the key -->
  <!-- pin: test/permission_forge/api/permission_set_custom_permissions_controller_test.rb#a locked set refuses a create, an update and a destroy with the 403 envelope -->
  <!-- pin: test/permission_forge/api/permission_set_custom_permissions_controller_test.rb#PATCH update switches is_active, audited, and the holder follows at once -->
  <!-- pin: test/permission_forge/api/permission_set_custom_permissions_controller_test.rb#PATCH update never changes the key: another key is a 422, the row's own is accepted -->
  <!-- pin: test/permission_forge/api/permission_set_custom_permissions_controller_test.rb#without the table every endpoint of a set answers 503; the declared keys still answer -->
  <!-- pin: test/permission_forge/api/permission_set_custom_permissions_controller_test.rb#GET /custom_permission_keys lists the declared keys in declaration order, with label, description and category -->
  <!-- pin: test/permission_forge/api/permission_set_custom_permissions_controller_test.rb#GET /custom_permission_keys pages the keys like every list; the old path is no endpoint -->
  <!-- pin: test/permission_forge/api/permission_set_custom_permissions_controller_test.rb#POST create reads the body section permission_set_custom_permission only -->
- **The admin shows custom permissions.** Home lists the rows whose key nobody declares any more, with whether each
  would grant again once its key is declared; a person's Effective access lists the keys they hold or a set blocks,
  with the sets that decide; a set's Audit trail and its CSV filter on the type "Custom permission". Nothing fails
  while the table is missing, nor for a row written past the model for another tenant's set (Home names it without
  a link; deleting a set removes such rows too) ([In the admin](docs/custom-permissions.md#in-the-admin)).
  <!-- pin: test/permission_forge/html/custom_permissions_other_tenant_test.rb#Home draws a row nobody declares whose set this tenant cannot see, without a link to it -->
  <!-- pin: test/permission_forge/html/custom_permissions_other_tenant_test.rb#destroying a set removes the rows of another tenant that name it, each with its destroy event -->
  <!-- pin: test/permission_forge/html/custom_permissions_admin_test.rb#Home lists each row nobody declares, says whether it would grant again, and links to its set -->
  <!-- pin: test/permission_forge/html/custom_permissions_admin_test.rb#Home and the attention count work without the table -->
  <!-- pin: test/permission_forge/html/custom_permissions_admin_test.rb#Effective access lists the keys a person holds or is blocked from, with the sets that decide -->
  <!-- pin: test/permission_forge/html/custom_permissions_admin_test.rb#a person with only custom permissions is not told they have no access -->
  <!-- pin: test/permission_forge/html/custom_permissions_admin_test.rb#Effective access names the muting sets of a key no set grants -->
- **The switch between granting and muting lists the custom permissions whose meaning flips.** Its confirmation page
  names each key the set holds active and the application declares: granted now and taken away after the switch, or
  the other way round.
  <!-- pin: test/permission_forge/html/custom_permissions_admin_test.rb#the switch-mode page lists the custom permissions whose meaning flips -->
  <!-- pin: test/permission_forge/html/custom_permissions_admin_test.rb#the switch-mode page lists no custom permission when none flips, nobody declares it, or the table is missing -->
  <!-- pin: test/permission_forge/html/custom_permissions_admin_test.rb#a set's audit trail filters on custom permissions -->

- **`config.admin_change_authorization`: who may change what a Permission Set or group contains.** A lambda
  `(controller, action, record)` asked before every change of a set's or group's contents — its header, mode and
  activation conditions, its Resources, fields, actions and record rules, a copy, a deletion, a set added to or removed
  from a group, anything turned on or off — in the admin screens (also on the confirmation pages of a deletion and a
  mode switch) and in the JSON API (there after `api_action_authorization` and the editable lock). One operation is
  asked the same way on both surfaces: first its base action (`:create`, `:update`, `:destroy`, `:clone`,
  `:generate_fields`), then every specific action that applies (`:switch_mode`, `:change_conditions`, `:toggle`,
  `:add_set`, `:remove_set`, `:clone`, `:acknowledge`); the first falsy answer refuses. `record` is the stored record
  (read again, read-only and frozen), for `:create` a read-only, frozen copy of the very record the request then saves,
  and for `:add_set` / `:remove_set` the group the set enters or leaves; nothing the hook does to what it receives
  reaches the save, and a copy is made from its source as stored. A refusal changes nothing, writes no change event and is recorded as
  `admin.auth_failed` / `api.auth_failed` (reason `change_not_authorized`); the screens go back with a message, the API
  answers its 403 envelope. Not set, everything is allowed, as before, and nothing extra is built or queried. Who
  holds a set stays with `admin_assignment_authorization`.
  <!-- pin: test/permission_forge/html/change_authorization_test.rb#every mutating admin route either asks admin_change_authorization or names a reason it does not -->
  <!-- pin: test/permission_forge/api/change_authorization_api_test.rb#every mutating API route either asks admin_change_authorization or names a reason it does not -->
  <!-- pin: test/permission_forge/html/change_authorization_test.rb#switching is_active anywhere asks :toggle after :update -->
  <!-- pin: test/permission_forge/api/change_authorization_api_test.rb#switching is_active on any record asks :toggle after :update -->
  <!-- pin: test/permission_forge/html/change_authorization_test.rb#moving a set into a group in the set editor asks :add_set of it; out of one :remove_set -->
  <!-- pin: test/permission_forge/api/change_authorization_api_test.rb#a set created in a group asks :add_set of it; a set moved between groups :add_set and :remove_set -->
  <!-- pin: test/permission_forge/api/change_authorization_api_test.rb#a create hands the hook a frozen copy: a hook that writes to it cannot change the stored row -->
  <!-- pin: test/permission_forge/html/change_authorization_test.rb#without the hook nothing is built or queried to ask it -->
  <!-- pin: test/permission_forge/html/change_authorization_test.rb#a group's is_active: every spelling the save reads asks :toggle exactly when it switches -->
  <!-- pin: test/permission_forge/html/change_authorization_test.rb#a group value that is not a group id is refused with 422 and asks no :add_set -->
  <!-- pin: test/permission_forge/html/change_authorization_test.rb#a new Resource names its Permission Set: the hook can tell whose set it joins -->
  <!-- pin: test/permission_forge/html/change_authorization_test.rb#the hook gets a stored record read again, read-only: writing to it cannot reach the save -->
  <!-- pin: test/permission_forge/services/permission_set_cloner_test.rb#copies the stored source, not changes made in memory to it or its loaded rows -->
- **`bin/rails permission_forge:audit` reports `set_changes_unrestricted` (low)** while `admin_change_authorization` is
  not set, **and `assignments_unrestricted` (low)** while `admin_assignment_authorization` is not set.
  <!-- pin: test/permission_forge/services/security_audit_test.rb#set_changes_unrestricted: admin_change_authorization unset is a low recommendation; set, it is gone -->
  <!-- pin: test/permission_forge/services/security_audit_test.rb#assignments_unrestricted: admin_assignment_authorization unset is a low recommendation; set, it is gone -->

### Changed

- **A bare `dup` of a stored row is checked like a new row.** Copying a Permission Set (`deep_clone`, the admin's
  Duplicate, a group copy) still keeps each row's stored values unchecked (an operator, mask strategy, IP list or
  custom permission key a later check refuses), so a copy never fails on a row stored before that check. A plain
  `record.dup` of a rule, field, set or custom permission row, or a dup of a row that was never saved, no longer
  inherits that exemption: it gets the checks of any new row. **No opt-out:** the exemption let a dup carry a value
  the checks refuse (a custom permission key nobody declares) into another set; copy sets with `deep_clone`.
  <!-- pin: test/permission_forge/models/permission_set_custom_permission_fixed_test.rb#a dup of an unsaved row is checked: it cannot carry a malformed key -->
  <!-- pin: test/permission_forge/models/permission_set_custom_permission_fixed_test.rb#the copy services keep an orphan: a copied set holds what its original holds -->
  <!-- pin: test/permission_forge/models/permission_set_custom_permission_fixed_test.rb#a dup of a stored rule with an operator stored past the checks is refused; the copy services keep it -->
- **The permission hash has a new section, `permissions[:custom_permissions]`, and the cache a new namespace, `v3:`.**
  The section is always present (`{}` when the person holds none): each declared key a set of theirs holds, `true`
  granted or `false` muted (Symbol keys once cached, like the rest of the hash). Code that reads `resources` is
  unaffected. A 0.15 entry has no such section, so 0.16 keeps its entries under `pf:v3:` and never reads a `pf:v2:`
  one (`Cache::UserKeys::ENTRY_NAMESPACE = 'v3'`, `PREVIOUS_ENTRY_NAMESPACES = ['v2']`): invalidations and
  `permission_forge:cache:clear` still remove the old keys. Each person's hash is built once after the deploy; during
  a rolling deploy, run `cache:clear` once after the last 0.15 process is gone if a stale entry until `cache_ttl` is
  not acceptable ([migration guide](docs/migration-guide.md#the-permission-cache-a-new-namespace)). **No opt-out:**
  a hash without the section would deny every custom permission, so no 0.16 process may read a 0.15 entry.
  <!-- pin: test/permission_forge/services/custom_permission_checks_test.rb#the hash always has the section, empty when the sets hold no custom permission -->
  <!-- pin: test/permission_forge/services/custom_permission_checks_test.rb#a cached hash without the custom permission section denies -->
  <!-- pin: test/permission_forge/services/custom_permission_checks_test.rb#an entry of the previous namespace (v2, 0.15) is never read: the hash is built again -->
  <!-- pin: test/permission_forge/cache/user_keys_test.rb#the entries live under v3, the v2 entries of 0.15 are the previous namespace -->

- **A field row added from the field drawer is created with its label, description and mask strategy in one insert**:
  one `resource_field.created` event that holds them, instead of a `resource_field.created` followed by a
  `resource_field.updated`. **No opt-out:** the second write is what let the saved row differ from the one the change
  hook was asked about.
  <!-- pin: test/permission_forge/html/change_authorization_test.rb#a field row from the drawer: the hook is asked about exactly the record the create saves -->
- **Adding a Resource needs the model's exact name** (`Customer`): a name that only resolves to it (`::Customer`) is
  refused with the form again (422). **No opt-out:** the form only ever posts the exact name; any other is checked as
  one name and saved as another.
  <!-- pin: test/permission_forge/html/change_authorization_test.rb#a model posted by any name but its own is refused with the form again, and nothing is saved -->
- **A Resource page's "Review and save" changes only that Resource**, its fields and actions. It used to apply the
  whole form it was sent, so a crafted request from one Resource page could also change the set's header or another
  Resource of the set. **No opt-out:** the page offers no control for anything else; the set editor still saves the
  whole set.
  <!-- pin: test/permission_forge/html/change_authorization_test.rb#a Resource page saves its own Resource only: never the set header or another Resource -->
- **The CRUD cell's and the action states' words moved under `ui.states`**, with every other state's, as 0.15
  announced; no word changes in en, sq or mk. `shared.crud_cell.muted` and `.needs_read_short` are now
  `ui.states.crud.muted` and `.needs_read`, `resource_actions.states.permitted` and `.not_permitted` are
  `ui.states.action.*`, and the words another state already had use its key: `shared.crud_cell.allowed` →
  `ui.states.effective.granted`, `.no` → `ui.states.effective.none`, `resource_actions.states.blocked` →
  `ui.states.effective.blocked`, both `unchanged` keys → `ui.states.field_level.leave`. **Opt out:** a host that
  overrides one of these keys in its own locale files renames it to the new key
  ([table](https://github.com/fetijashari/permission_forge/blob/main/docs/migration-guide.md#if-you-override-the-gems-state-words));
  the gem's own locales need nothing.
  <!-- pin: test/permission_forge/i18n_test.rb#the CRUD cell and the action states are worded under ui.states in every locale: the 0.15 namespaces are gone -->
  <!-- pin: test/permission_forge/i18n_test.rb#the merge kept every word: the CRUD cell and the action states read as in 0.15, in every locale -->
  <!-- pin: test/permission_forge/i18n_test.rb#one state, one label: no English label repeats within the label namespaces -->

### Removed

- **An `api_auth` that sets `@admin = true` on the controller no longer opens `GET /api/stats`** (deprecated in
  0.15). **BREAKING** for a host that still relies on it: while `api_stats_require_admin` is on (the default) and
  `config.api_stats_authorization` is unset, the stats are a 403 for every caller, recorded as `api.auth_failed`
  (reason `stats_not_authorized`). Set `config.api_stats_authorization = ->(controller) { … }` instead, or
  `api_stats_require_admin = false` to open the stats to every caller `api_auth` admits. The security audit's
  `api_authorization_unset` note no longer mentions the flag.
  <!-- pin: test/permission_forge/api/dashboard_controller_test.rb#an @admin set by api_auth no longer allows the stats -->
  <!-- pin: test/permission_forge/services/security_audit_test.rb#an API with api_auth whose authorization lambdas are unset gets an info note naming each and what it guards -->
- **`PermissionForge::Admin::SensitiveColumns`** (deprecated in 0.15): use `PermissionForge::SensitiveColumns`, the
  same class. **BREAKING** for a host that still names the old constant: it now raises `NameError`.
  <!-- pin: test/permission_forge/sensitive_columns_test.rb#PermissionForge::Admin::SensitiveColumns is gone: the old name raises NameError -->
- **`pf_time_ago`** (`ApplicationHelper`, deprecated in 0.15): use `pf_relative`, which it already answered as.
  **BREAKING** for a host view or helper that still calls it: it now raises `NoMethodError`.
  <!-- pin: test/permission_forge/helpers/application_helper_test.rb#pf_time_ago is gone: no helper defines it and no view of the gem calls it -->

### Fixed

- **A dup of a row the copy services made is checked like any new row.** The copy marker (which lets a copy keep a
  value stored before a check existed) was copied by Ruby's `dup` too, so a `dup` of an unsaved copy skipped those
  checks; it now starts unmarked.
  <!-- pin: test/permission_forge/models/permission_set_custom_permission_fixed_test.rb#a dup of a copy is a bare dup: it does not inherit the copy marker past the checks -->

### Security

- **Anyone who passed the admin authentication could change any Permission Set, one they hold included**: widen it,
  switch a Muting Permission Set to granting (which inverts every row), drop its conditions. No host hook was asked
  before such a change (`admin_assignment_authorization` covers only who holds a set). Set
  `admin_change_authorization` to close it; the security audit recommends it.
  <!-- pin: test/permission_forge/html/change_authorization_test.rb#a truthy answer lets the change through, and the controller is passed -->
  <!-- pin: test/permission_forge/html/change_authorization_test.rb#permission_sets#switch_mode asks admin_change_authorization the base action first; a refusal changes nothing -->
- **The "New Permission Set" form reads the group id the same way for the lock check and for the write.** A group
  value that is not a group's id, or names no group, is refused with the form again instead of creating the set
  outside any group.
  <!-- pin: test/permission_forge/security/hierarchical_lock_html_test.rb#a new set is not created inside a locked group through an id the database casts and the lock does not -->
  <!-- pin: test/permission_forge/security/hierarchical_lock_html_test.rb#a new set naming a group that is not an id, or names no group, is refused with the form again -->
- **Review and save asks `admin_change_authorization` about the very changes it saves.** The set editor and the
  Resource page built their change set twice, once for the hook and once for the save, so a row another request added
  or removed in between could be saved without the hook being asked about it (a custom permission created after only
  its switch was asked). The change set is now built once per request, and a row added or removed between the hook
  and the save refuses the whole save: nothing is saved and no change event is written. So does a set switched to the
  other mode or locked meanwhile (the save locks the set's row and reads `is_muting` and `is_editable` again), and a
  row added meanwhile in a save that also changes the set's header says so instead of "custom permissions is invalid".
  <!-- pin: test/permission_forge/html/change_set_race_test.rb#a custom permission row removed after its :toggle was asked is not created again -->
  <!-- pin: test/permission_forge/html/change_set_race_test.rb#a set switched to muting after the hook was asked is not saved: changed meanwhile -->
  <!-- pin: test/permission_forge/html/change_set_race_test.rb#a set locked after the hook was asked is not saved: changed meanwhile -->
  <!-- pin: test/permission_forge/html/change_set_race_test.rb#a row added meanwhile, with a header change in the same save, says changed meanwhile -->
  <!-- pin: test/permission_forge/html/change_set_race_test.rb#a custom permission row added after its :create was asked is not switched on -->
  <!-- pin: test/permission_forge/html/change_set_race_test.rb#a field row removed after the Resource page was asked is not written back -->
  <!-- pin: test/permission_forge/html/change_set_race_test.rb#the hook and the save share one change set: the save reads the request once -->

### Documentation

- **`docs/controller-actions.md` no longer says a controller without a model can only borrow a model's Resource**: its
  Limits point such a controller to `require_custom_permission`.
  <!-- pin: docs/controller-actions.md#limits -->
- **Declarations and the permission cache**: a cached entry keeps the declarations of the process that built it, so a
  key declared later is denied until the person's permissions are rebuilt; `bin/rails permission_forge:cache:clear`
  after the deploy makes it take effect at once. A removed declaration stops granting at once.
  <!-- pin: docs/custom-permissions.md#declarations-and-the-cache -->
- **The view helper `custom_permission?` and `user.custom_permission?` answer different questions**: the helper what
  the guard decides (`custom_permission_guard_bypass` included), the model check what the Permission Sets grant (no
  bypass). `CustomPermissions::Guard::Decision`, what `Guard.call` answers, is public API.
  <!-- pin: docs/custom-permissions.md#in-views -->

## [0.15.1] - 2026-11-17

### Added

- **The Permission Sets list summarises each set.** New columns give the number of Resources (and the share of the
  app's models), what they allow (Full access, Read-only, Some changes, or Takes access away for a muting set, with
  the Read, Create, Edit and Delete counts and how many Resources have View All and Modify All) and what narrows them
  (active row rules and masked fields, each with the number of Resources it is on; rules that View All bypasses are
  counted as ignored). The counts read `PermissionHashBuilder.granted_flags` and `FieldLevel`, so a row written past
  the validations counts for what it grants, and the list reads the same number of queries whatever the number of
  sets and Resources (#24).
  <!-- pin: test/permission_forge/html/permission_sets_index_summary_test.rb#a row summarises the set instead of listing its Resource names -->
  <!-- pin: test/permission_forge/admin/set_summaries_test.rb#every granting flag combination is counted as PermissionHashBuilder.granted_flags grants it -->
  <!-- pin: test/permission_forge/html/permission_sets_index_summary_test.rb#the list reads a constant number of queries, however many sets and Resources -->
- **A set's Resources open in place, by model group or one by one.** "Show model groups" and "Show Resources" on each row
  load the new page `/permission_sets/:id/overview` under the row (without JavaScript it opens as a page): model groups by
  namespace, then every Resource with its flags (`R C E D │ V M`) and its marks for row rules, rules View All bypasses
  and masked fields. The counts in the Narrowed by column open the Resources they count.
  <!-- pin: test/permission_forge/html/permission_sets_index_summary_test.rb#the overview page: groups, then one family, then the narrowed Resources -->
  <!-- pin: test/permission_forge/html/permission_sets_index_summary_test.rb#with X-PF-Fragment the overview is the bare body the list loads in place -->
- **The Permission Sets search also finds a set by the name of one of its Resources**, and the row says which ones.
  <!-- pin: test/permission_forge/html/permission_sets_index_summary_test.rb#a search finds a set by the name of one of its Resources and says which -->

### Changed

- **The Permission Sets list no longer prints every Resource name under each set** (a set with a hundred Resources
  made a row taller than the screen); the names are one click away in the overview above. **No opt-out:** the list's
  layout is not configurable; the set's Resources tab is unchanged.
  <!-- pin: test/permission_forge/html/permission_sets_index_summary_test.rb#a row summarises the set instead of listing its Resource names -->

### Fixed

- **The audit screens no longer fail with a 500 while the audit table does not exist.** `config.audit_events = :auto`
  promises that an unrun migration breaks nothing, but the Audit log page, an event page, the log's CSV and JSON exports,
  the audit tabs of a person and of a Permission Set and `GET /api/audit_events` queried the table anyway
  (`PG::UndefinedTable`). They now check `Admin::AuditLog.table?`, the check the Home card and the security audit already
  use, on every request, so they recover as soon as the migration has run. The pages render a notice (run
  `bin/rails generate permission_forge:upgrade` and migrate, or "audit events are turned off" for `false`); the exports
  answer 503, and the API answers 503 in its usual error envelope. With `audit_events = true` the screens explain too
  rather than raise: that setting makes a missing table fail changes loudly, and a screen that only reads has nothing to
  fail, so a notice is more useful than a 500 (a view of the log is not recorded while there is no table). Only that
  view is left out: an export that still has data without the table (who holds what, the changes CSVs) and a view of
  someone's effective access are recorded as ever, so with `true` they still fail rather than go through unrecorded.
  The API's 503 is declared in `Api::Schema::ERRORS`.
  <!-- pin: test/permission_forge/html/audit_screens_without_table_test.rb#the log page and one event show the upgrade notice instead of failing -->
  <!-- pin: test/permission_forge/html/audit_screens_without_table_test.rb#with audit_events true the screens still render with the failing notice -->
  <!-- pin: test/permission_forge/api/audit_events_controller_test.rb#without the audit table the endpoints answer 503 in the error envelope, never 500 -->
  <!-- pin: test/permission_forge/html/audit_screens_without_table_test.rb#with audit_events true an export or an effective access view is refused, never unrecorded -->
- **On Rails 8.2 (main), an alias an abstract class declares is guarded on the models below it.** Rails 8.2 generates
  an abstract class's `alias_attribute` methods in each model below it, in front of the guarded reader and writer the
  gem had placed on the abstract class: with `MaskedAttributes` on such a model, `record.mail` returned a hidden or
  masked `email` as stored and a mask posted back through the alias was written. The accessors are now defined where
  that Rails generates the methods (`AliasAccess.generated_in`; canary `inherited_alias_generation`). Rails 7.1 to 8.1
  are not affected. <!-- pin: test/permission_forge/concerns/masked_attribute_aliases_test.rb#PfAliasConcrete: the alias reader returns what the column's getter returns -->
- **On Rails 8.2 (main), the memory, null and Memcached stores are written key by key again.** Rails 8.2's local-cache
  layer overrides `write_multi_entries` only to forget the request's copies, and the memory and null stores now have
  that layer, so `RailsCache.multi_write?` took them for stores that send one batch and trusted one answer for all
  keys; Rails 8.2's Memcached store does send one batch but answers nil either way, so every bulk invalidation there
  was reported as not confirmed. The check now looks past the layers named in `RailsCache::UNJUDGED_BATCHES`.
  <!-- pin: test/permission_forge/cache/rails_cache_test.rb#a layer that only hands a batch on does not make a store a batching one -->

## [0.15.0] - 2026-10-19

Upgrading from 0.14 is the three steps of the
[migration guide's checklist](https://github.com/fetijashari/permission_forge/blob/main/docs/migration-guide.md#upgrading-to-015):
no generator to run (`permission_forge:upgrade` is for installs older than 0.13), `bin/rails permission_forge:audit`
before the deploy — it lists the stored rows this release reads differently (rules that match nothing, broken
activation conditions, variant rows, unknown mask strategies) — and an RLS re-sync after it. From 0.13, see
[From 0.13](https://github.com/fetijashari/permission_forge/blob/main/docs/migration-guide.md#from-013): a revocation
made on 0.15 does not reach what 0.13 processes have cached. Most Changed
entries need nothing from you. These may need a change in your app or its clients: **A mapped controller action no
Permission Set manages is refused (403) unless `unconfigured_action_strategy = :allow`.** (manage the actions the
audit lists as `unmanaged_actions_refused` — with tenancy, in each tenant named — or opt out), **An unrescued denial answers 403 Forbidden instead of 500.**
(add `public/403.html`, or rescue the errors), **RLS: `RlsPolicyGenerator::GENERATOR_VERSION` is 7** (run `permission_forge:rls:sync` after the deploy), **`include_nulls` is off unless asked for — in code, through
the JSON API and in the admin's rule builder alike.** (pass `include_nulls: true` where a rule should let empty values
through), **A refusing `api_auth` answers 401 Unauthorized instead of 403.** and **API: a value of the wrong shape for
its attribute is a 422 keyed by it, never dropped or cast.** (API clients), **A Permission Set, a group or a rule
created without a name — or renamed to a blank one — is refused, and a rule created without a blocked message stores
none.** (code and API clients that create without a name, or with a blank one), **More warnings are SECURITY warnings.** (log alerts that match the warning text), and **`config.preset = :strict` sets
`masked_attributes_nil_user_strategy = :hide_in_requests`, and new installs get it from the generator** (pages that
read a masked model before sign-in).

### Added

- **`rake permission_forge:audit` reports every kind of rule that matches nothing.** `Operators::RuleProblem::KINDS`
  is the one taxonomy, and each kind lands in exactly one finding: `missing_rule_columns` ("Rules naming a column,
  table or association that does not exist": High while people hold the set, otherwise Medium; set, resource, field,
  operator, value, rule and people per item) lists a rule whose field name is not a column of its table, one whose
  name is qualified with a table this database does not have, one whose field name is not a name (a trailing or
  doubled dot), and a join rule whose `field_accessor_path` names an association its model does not have (`ownr`) or
  one no join can be built through (a polymorphic `belongs_to`, a scope that takes the record, a `:through` or
  `inverse_of` naming nothing, a class that cannot be loaded); the new `unknown_rule_operators` (High while held,
  otherwise Medium) lists rules with an operator or join type this version does not know (written by a newer version
  in a rolling deploy, by another application on the shared tables, or past the model); the new
  `foreign_table_names` (Info) lists rules qualified with a real table of another model, which are left to the
  database. Run it before upgrading.
  <!-- pin: test/permission_forge/services/security_audit_test.rb#a rule naming a column its table does not have is a high finding while people hold the set -->
  <!-- pin: test/permission_forge/services/security_audit_test.rb#a rule whose association path cannot be followed is a high finding while people hold the set -->
  <!-- pin: test/permission_forge/services/security_audit_rule_check_test.rb#each kind lands in exactly one finding -->
- **Home lists the rules that match nothing.** A "Rules that match nothing" card on the admin's Home lists every active
  rule in effect that the audit lists under `missing_rule_columns`, `unknown_rule_operators` or `unusable_rule_values`
  (`AttentionItems#broken_rules`, by `Operators::RuleProblem`) — a missing column, table or relationship, a condition
  or a way of joining this version does not know, a value the field cannot hold — with why, the name as stored
  ("Matches nothing: `stauts` is not a column of Customer"), how many people hold the set, and **Fix rule** (the
  rule's edit page; for a locked set the Locked badge and **Open rules**). The Rules tab, the rule's edit page and a
  person's effective access say the same, in every locale.
  <!-- pin: test/permission_forge/html/broken_rules_admin_test.rb#Home lists each rule in effect that matches nothing, with why, linking to the rule -->
  <!-- pin: test/permission_forge/html/broken_rules_admin_test.rb#Home, the Rules tab and the edit page say why, for every kind, in every locale -->
- **`rake permission_forge:audit` reports fields naming nothing on their model** (`integrity/unknown_fields`). A
  `ResourceField` named `zzz` (or `emial`) on a `Customer` Resource was saved — 201 through the API — and configured
  nothing, so a typo went unnoticed. The audit now lists the rows in effect whose name is none of: a column of the
  model's table (read again before it is listed), an attribute or `alias_attribute`, a declared or discovered virtual
  field, a public reader or writer, or a configured variant (`field_variant_mappings`) of one of those or of another
  row of the Resource — on the model or on a loaded single-table-inheritance subclass of it. Low when a muting set
  holds one (it mutes nothing it was meant to), otherwise Info; set, resource, field and people per row; Resources
  whose model the app cannot load are skipped. Saving still accepts such a name: `FiltersResponseAttributes` filters
  any key of a hash, so a key only a serializer computes is configured by a row of its name — declare it in
  `extra_fields_for_permissions` to say it is meant.
  <!-- pin: test/permission_forge/services/security_audit_unknown_fields_test.rb#a row naming nothing on its model still saves, and the audit lists it (info for a granting set) -->
  <!-- pin: test/permission_forge/services/security_audit_unknown_fields_test.rb#a muting set holding one makes it low: it mutes nothing -->
- **`rake permission_forge:audit` reports fields masked with a strategy this app does not know**
  (`integrity/unknown_mask_strategies`: High while people hold the set, otherwise Medium — a row written past the
  model, a blank, or a custom strategy since removed from `config.custom_mask_strategies`). Such a field is masked
  fully until the row or the configuration is fixed.
  <!-- pin: test/permission_forge/services/security_audit_integrity_check_test.rb#a field in effect with a mask strategy this app does not know is reported, high while people hold the set -->
- **`rake permission_forge:audit` reports `secret_rule_columns`** (Medium): record rules in effect that compare a
  password digest, a token, an `encrypted_*` column or a secret (`config.rule_secret_column_patterns`, by name; an
  attribute declared with `encrypts` is `encrypted_rule_columns`, under Changed). The item leaves the rule value out.
  <!-- pin: test/permission_forge/admin/attention_parity_test.rb#secret_rule_columns: the audit's finding is on a Home card (secret_rules) -->
- **`rake permission_forge:audit` has a `conditions` check**: `incomplete_conditions` (Medium — stored activation
  conditions nobody can judge: an IP entry that is not an address, a list with no entry, the same start and end hour,
  one hour of the two, an hour outside 0–23 — with what each set does now) and `variant_rows_conflict` (Info — a row
  next to an explicit row for one of its variants; the explicit row decides).
  <!-- pin: test/permission_forge/services/security_audit_conditions_check_test.rb#incomplete_conditions lists every stored row the validation would refuse, saying what each does now -->
- **Three more Home cards for what the security audit reports**: fields masked with a strategy this app does not
  know (`unknown_mask_strategies`, with a link to the field drawer), Permission Sets whose activation conditions nobody
  can judge (`incomplete_conditions`, with a link to the Conditions tab) and record rules that compare a secret column
  (`secret_rule_columns`). Home and the audit read the same rows (`ResourceField.with_unknown_mask_strategy`,
  `PermissionSet.with_broken_conditions`, `AttentionItems#secret_rules`).
  <!-- pin: test/permission_forge/admin/attention_parity_test.rb#unknown_mask_strategies: the audit's finding is on a Home card (unknown_mask_strategies) -->
- **`config.rule_secret_column_patterns`** — the column names a record rule may not compare
  (`PermissionForge::SecretColumns`, matched against the column name in lower case; default
  `[/\Apassword_digest\z/, /_digest\z/, /token/, /\Aencrypted_/, /_secret/]`). Listed on the Settings page (Record
  rules) and in the configuration reference. See **Changed** for what it refuses.
  <!-- pin: test/permission_forge/models/permission_set_rule_secret_columns_test.rb#rule_secret_column_patterns takes a list of regular expressions -->
- **`NotAuthorizedError#failure_messages`.** The `failure_message` of each row-level rule that denied the record, as
  the admin wrote it, in rule order and without repeats (`[]` when no rule denied), so a host can render a friendly 403
  without parsing `message` (`[Forbidden by Rule: <name>] with message: <failure_message>`). Only the rules that deny
  the record on their own are named (each rule is checked against the record on the denial path, one query per rule;
  should no single rule deny — a custom operator that is not a plain filter — the cumulative attribution is kept, so a
  denial never names no rule). A rule whose `failure_message` is blank gives `permission_forge.denials.rule_default`
  in the current locale ("You do not have permission to perform this action."). `message`, `details` and the
  `access.denied` event's `messages` use the same list of rules. See
  [Handling Denials](docs/row-level-rules.md#handling-denials).
  <!-- pin: test/permission_forge/concerns/permission_scoped_findable_test.rb#NotAuthorizedError#failure_messages are the denying rules' own messages, without parsing -->
  <!-- pin: test/permission_forge/concerns/permission_scoped_findable_test.rb#a denial names only the rules that deny the record on their own, in rule order -->
  <!-- pin: test/permission_forge/concerns/permission_scoped_findable_test.rb#a denial no single rule explains falls back to the cumulative attribution, never to no rule -->
  <!-- pin: test/permission_forge/services/rule_blame_property_test.rb#a denial blames exactly the rules that exclude the record on their own, in rule order -->
- **The install generator prints the next steps.** After the files it lists `bin/rails db:migrate` (not with
  `--skip-migration`), the mount line, where the admin credentials go (`PF_ADMIN_USER` / `PF_ADMIN_PASSWORD`, or your
  own admin controller), `bin/rails permission_forge:audit` and a link to the Quick Start, plus the line that makes
  `can_*?` work: `include PermissionForge::Concerns::PermissionedUser` in your User model. `rails destroy` prints none.
  <!-- pin: test/permission_forge/generators/install_generator_next_steps_test.rb#an install prints the next steps after the files -->
  <!-- pin: test/permission_forge/generators/install_generator_next_steps_test.rb#rails destroy prints no next steps -->
- **A boot warning in development when the permission cache is per process.** Rails 8.0+ generates
  `config.cache_store = :memory_store` for development (7.1/7.2: after `bin/rails dev:cache`) and the generated
  initializer caches through `Rails.cache`, so a permission change made from a console, `bin/rails runner`, a rake
  task or `db:seed` invalidated only that process's cache: a running server kept the permissions it had cached until
  `cache_ttl` (an hour) or a restart, and the change looked lost. The development boot now says so, with the two
  remedies (`config.cache_store = :file_store, "tmp/cache/store"` in `config/environments/development.rb`, or
  `cache_backend = :null` in development), when `cache_backend` is `:memory` or the store is a `MemoryStore`; file,
  Redis, Solid Cache, Memcached and null stores are not warned about. The generated initializer's comment above
  `cache_backend` and [Cache Consistency](docs/configuration.md#cache-consistency) say so.
  <!-- pin: test/permission_forge/cache_warnings_test.rb#development with Rails.cache as a :memory_store warns, naming what happens and both remedies -->
  <!-- pin: test/permission_forge/cache_warnings_test.rb#the development warning reads right in any process, not only a server -->
  <!-- pin: test/permission_forge/cache_warnings_test.rb#development with a shared or a null store does not warn -->
- **A boot warning for an API-only application that mounts the engine** (`config.api_only = true`): it names the
  middlewares its admin screens need (`ActionDispatch::Cookies`, `ActionDispatch::Session::CookieStore`,
  `ActionDispatch::Flash`) and the lines to add — without them every admin page that renders a form is a 500; the
  JSON API works without them. Checked once the routes are drawn (it never draws them); an app that uses only the
  API sets `config.api_only_admin_warning = false`.
  <!-- pin: test/permission_forge/boot_checks_api_only_test.rb#the warning goes through the emitter and names the middlewares and the lines to add -->
  <!-- pin: test/permission_forge/boot_checks_api_only_test.rb#the warning comes when the routes are drawn, which the check never does itself -->
  <!-- pin: test/permission_forge/boot_checks_api_only_test.rb#config.api_only_admin_warning = false silences the warning (an app that uses only the JSON API) -->
- **One cache outcome for every operation that clears cached permissions.** `PermissionForge::Cache::Outcome`
  (`confirmed`, `process_local`, `in_request`, `unconfirmed`), measured by `Cache::Report`, is what the terminal, the
  admin flash, the API body and the summary audit event report: `PermissionCacheClearer`, `DataSubjectErasure`,
  `ExpiredAssignmentCleaner`, `ConsentWithdrawalHandler` and `BulkPermissionSetAssignment` answer it under `cache:`;
  `cache.cleared`, `erasure.performed`, `cleanup.expired_assignments` and `consent.withdrawn` record it in their data
  (`cache.settled` the answer of the last two once their cache work ran); the admin's flashes (one assignment's
  changes and a batch of edits too), `POST /api/permission_sets/:id/users/bulk` (`cache: {…}`) and `POST` / `DELETE
  …/users` (`meta.cache`) say when the store did not confirm and when it lives in one process; inside a caller's
  transaction every one of them reports `confirmed: nil` (`Cache::Report#deferred?`). `process_local` is
  `PermissionForge.cache.process_local?` (`cache_backend = :memory`, or `Rails.cache` a `:memory_store`): there a clear
  from rake reaches the rake process only, which the terminal said and the audit log did not.
  <!-- pin: test/permission_forge/audit/cache_scope_events_test.rb#erasure.performed on the suite's memory store says process-local in the event and the result, in every locale -->
  <!-- pin: test/permission_forge/services/permission_cache_clearer_test.rb#every event says whether the clear reached only this process (a memory store) or a shared store -->
  <!-- pin: test/permission_forge/audit/cache_scope_events_test.rb#cleanup.expired_assignments on a shared store says process_local false and reads without a suffix -->
- **The audit log says which processes kept their cached permissions.** One suffix per locale for an event whose
  data says `process_local: true`, chosen by where the operation ran and what the store said: in a web server process
  (an admin or API request, a host controller), "The cached permissions were cleared in this server process only (an
  in-memory store): the other web workers and the job processes kept theirs."; from a rake task, runner, console or
  job, "The cached permissions were cleared only in the process that ran it (an in-memory store): every other process
  kept theirs."; when the store did not confirm, "The cache store lives in each process (an in-memory store): the other
  processes keep their cached permissions either way." (`audit_log.cache_scope.server_process` / `own_process` /
  `unconfirmed`, en/sq/mk). On a shared store the sentence reads as before.
  <!-- pin: test/permission_forge/html/audit_sentences_test.rb#a clear made from an admin request names the other workers, not the server itself -->
  <!-- pin: test/permission_forge/html/audit_sentences_test.rb#a cache clear that reached only its own in-memory store says so; one on a shared store reads as before -->
- **`PermissionForge::RakeOutput`: one presenter for what the rake tasks print.** `rake permission_forge:erasure`,
  `cleanup_expired_assignments`, `cache:clear` and `audit_events:purge` print one line per key of the result their
  summary event records (the cache outcome included: "Cached permissions removed", "Cache scope", "Ran in"), name
  people as the admin does (`Admin::PersonLabel`; "id 7 (not in the people list)" for someone outside
  `user_list_resolver`) instead of `User 7` / `User IDs: 1, 2`, and say "would" on a dry run; `expired_assignments`
  and `stale_assignments` name people the same way. The erasure prints how many audit-log name labels it would clear
  (dry run) or cleared, as actor and as subject, as `erasure.performed` records them;
  `Services::DataSubjectErasure` returns them (`actor_labels_to_clear` / `record_labels_to_clear` in a dry run,
  `actor_labels_cleared` / `record_labels_cleared` otherwise).
  <!-- pin: test/permission_forge/tasks/rake_output_contract_test.rb#permission_forge:erasure prints every key its summary event records, on the memory store with the process-local note -->
  <!-- pin: test/permission_forge/tasks/rake_output_test.rb#the erasure says how many audit-log name labels it cleared -->
  <!-- pin: test/permission_forge/services/data_subject_erasure_test.rb#a dry run counts the name labels to clear, the run returns the ones it cleared -->
- **`rake -T permission_forge` shows every description whole.** Every task's first sentence is at most 100
  characters, ends on a word (the erasure task's stopped at "(supports GDPR Art"; it now says "Article 17") and the
  description names every environment variable the task reads (`ACTOR=`, `REASON=`, `USER_ID=`, `DRY_RUN=`,
  `FAIL_ON=`, `FORMAT=`, `THRESHOLD_DAYS=`).
  <!-- pin: test/permission_forge/tasks/rake_descriptions_test.rb#permission_forge:erasure: the first sentence shows whole in rake -T -->
  <!-- pin: test/permission_forge/tasks/rake_output_test.rb#the erasure task description is not cut at an abbreviation -->
- **`config.api_stats_authorization`.** A lambda called with the controller that decides who may read
  `GET /api/stats` while `api_stats_require_admin` is on (the default); a truthy answer allows. It replaces an
  `api_auth` that set `@admin = true` on the controller (see Deprecated). A refusal answers 403 with a body (it had
  none) and is recorded as `api.auth_failed` with reason `stats_not_authorized`; while the lambda is unset the 403
  names it. See [Dashboard Stats](docs/admin-api.md#dashboard-stats).
  <!-- pin: test/permission_forge/api/dashboard_controller_test.rb#api_stats_authorization decides who reads the stats -->
  <!-- pin: test/permission_forge/api/dashboard_controller_test.rb#GET /api/stats with api_stats_require_admin true and no api_stats_authorization is a 403 that names it -->
- **`PermitsAttributes.call(..., report: true)` says what was dropped.** It answers a `PermitsAttributes::Result`:
  `params` (the filtered Hash, as before), `dropped` (the paths of the dropped keys, never values), `dropped?` and
  `dropped_fields` (the top-level keys), so a controller can say "Not saved: status, notes" instead of a silent
  success. The paths are collected whether or not `params.filtered` is heard; with no model (`resource: nil`) every
  key is reported as dropped. Without `report:` the return value is the Hash, unchanged. See
  [Telling the user what was not saved](docs/field-filtering.md#telling-the-user-what-was-not-saved).
  <!-- pin: test/permission_forge/services/permits_attributes_test.rb#report: true answers the same filtered hash plus the dropped paths -->
  <!-- pin: test/permission_forge/services/permits_attributes_test.rb#report: true with no model to filter for lists every key, with or without a user -->
- **Bulk assignment reports the ids it skipped.** `POST …/users/bulk` answers `skipped` next to `assigned`, `revoked`
  and `invalidated`: the requested ids that name nobody `user_list_resolver` lists (`[99]`; `[]` when none), so a typo
  in an automated list no longer goes unnoticed. An id outside the resolver and an unknown one read the same.
  <!-- pin: test/permission_forge/api/permission_set_users_controller_test.rb#POST bulk reports the ids it skipped: nobody, or outside user_list_resolver -->
- **`permission_set_group_id` takes the group's uuid.** The API answers with uuids (`api_record_identifier = :uuid`),
  but `PATCH`/`POST …/permission_sets` read `permission_set_group_id` only as a numeric id: the group's uuid was a 422.
  Under `:uuid` it now takes the uuid or the id; under `:id`, the id. The value is looked up in the current tenant
  like every identifier (see Fixed for a uuid that starts with digits).
  <!-- pin: test/permission_forge/api/record_identifier_test.rb#under :uuid permission_set_group_id takes the group uuid, or its id -->
  <!-- pin: test/permission_forge/api/record_identifier_test.rb#under :id permission_set_group_id takes the id only -->
- **API `GET /api/permission_sets/:id` answers `allowed_ip_list`** (the entries as the engine reads them) beside
  `allowed_ips`.
  <!-- pin: test/permission_forge/api/permission_set_conditions_api_test.rb#the serializer shows the entries as the engine reads them -->
- **Cross-set unmasking findings name the masking sets too.** `GdprFieldAuditor`'s `:cross_set_unmasking` finding
  gains `masked_in` (the names of the granting Permission Sets that mask the field), `rake permission_forge:audit_masks`
  prints them ("masked in Permission Set Support") and `rake permission_forge:audit` lists them in parentheses after
  the set that unmasks. The other keys are unchanged.
  <!-- pin: test/permission_forge/services/gdpr_field_auditor_test.rb#a cross-set finding names the sets that mask the field -->
  <!-- pin: test/permission_forge/services/security_audit_test.rb#cross-set unmasking names the set that unmasks and the sets that mask -->
- **`MaskValue.call!`** (strict: raises for a strategy this app does not know — the admin preview, the validation),
  **`MaskValue.known?`**, and the **`mask_strategy_unknown.permission_forge`** notification (payload `strategy`,
  `fallback`), published once per process per name together with a warning.
  <!-- pin: test/permission_forge/services/mask_value_test.rb#call reports a strategy it does not know once per process per name: a warning and a notification -->
- **`PermissionForge::ModelLookup.model_for(name)`** — the one definition of "this name is a model with a table"
  (an ActiveRecord class, not abstract, whose table exists; nil for `Kernel`, `String`, an abstract model, a model
  without its table, a constant whose file raises as it loads).
  <!-- pin: test/permission_forge/model_lookup_test.rb#anything that is not a model with a table is nil -->
- **The JSON API's `POST …/resources/:id/generate_fields` answers 422** `{ "name": ["names no model this app can
  load"] }` for a Resource named after a constant that is no model (`Kernel`), instead of a 500 or the generic
  message.
  <!-- pin: test/permission_forge/api/resources_controller_test.rb#POST generate_fields on a Resource naming no model this app can load is a 422 on name -->
- **`PermissionForge::ActivationConditions`**: the one reading of a Permission Set's `allowed_ips`
  (`#allowed_ip_list`, `#allowed_ip_ranges`, `#invalid_ip_entries`) and hour window (`#hours_window`: `set?`,
  `wraps?`, `broken?`, `include?`), with `#conditions_broken?` / `#condition_problems`; included in `PermissionSet` and
  `ConditionalSets::Member`, read by the evaluator, the admin Conditions form, the sentences, the API serializer and
  the audit.
  <!-- pin: test/permission_forge/models/permission_set_condition_rows_test.rb#hours_window: none, a window, an overnight window, and the broken shapes -->
- **`PermissionHashBuilder.granted_flags(resource)`**: the one definition of what a granting Resource row grants after
  its dependencies; **`FieldPermissionMerger.targets_of(rows, variants)`**: the one definition of which names a
  resource's rows write and in what order.
  <!-- pin: test/permission_forge/services/field_permission_merger_test.rb#targets_of lists own names first, then the variants no row of the resource names -->
- **`PermissionForge::SensitiveColumns`** — the one definition of "this column looks like personal data, with this
  mask": `config.gdpr_field_patterns` first, then the host's `filter_parameters` (strategy `full`) while
  `filter_parameters_integration` is on. `match(name)` answers a `Match` (`pattern`: the alternative that matched or
  `filter_parameters`; `strategy`; `source`). The admin's presets, Sync, Fields tab and Home, the field generator,
  `GdprFieldAuditor` and the boot warning all ask it.
  <!-- pin: test/permission_forge/sensitive_columns_test.rb#matches gdpr patterns with the alternative that matched, its strategy and the source -->
- **One row builder for generated field rows** — `ResourceFieldGenerator.build(resource:, column:, level:)` /
  `.rows(resource)` (`ResourceFieldGenerator::RowBuilder`, reading the level tables of `PermissionForge::FieldLevel`,
  moved from `Admin::FieldLevel`, which stays as an alias): the flags of the level, the privacy default (under
  `gdpr_defaults`, on a granting set, a sensitive column granted Read-only starts Masked; Editable masks nothing;
  Hidden stays Hidden), Rails' timestamps at most read-only, the recommended mask strategy on every row, the label,
  and no row for a level that is none (Unchanged on a muting set). The admin's presets and "Sync fields"
  (`Admin::ColumnFields`), the Fields tab's bulk add (`Admin::ChangeSet`) and the generator (the API's
  `generate_fields`, `Resource.grant_full_access!`, the console) write the same row for the same level.
  <!-- pin: test/support/decision_parity/fields.rb#(a) Customer, muting=false, gdpr_defaults=true, read: presets, bulk and the generator write the same rows -->
  <!-- pin: test/permission_forge/services/resource_field_generator_gdpr_test.rb#build: the privacy default masks a sensitive column granted Read-only, and only that -->
- **`ResourceField#exposes_in_clear?`** and the scope **`ResourceField.exposing_in_clear`** — the one definition of
  "readable in the clear" (active, read on, no mask) that the GDPR audit, the security audit's `personal_data`
  check, Home's privacy card and the boot warning ask.
  <!-- pin: test/permission_forge/models/resource_field_in_clear_test.rb#the predicate and the scope agree on every combination of active, read and mask -->
- **`Admin::EditableLock.locked?(record)` walks the chain and `EditableLock.permits?(record, action)` is the one
  table of what the admin may offer on a locked record** (`:edit`, `:add`, `:toggle`, `:delete` — also the container,
  a set in a locked group —, `:grant` / `:revoke` / `:change_expiry` by direction, `:duplicate` and `:review` always).
  Every view asks it (`pf_locked?`, `pf_lock_badge(record)`); `html/locked_pages_test.rb` renders every page for a
  locked set, resource, field, rule, group and Muting Permission Set and checks every enabled control against it.
  <!-- pin: test/permission_forge/html/locked_pages_test.rb#a locked Permission Set offers no change to what it holds, only duplicate, review and narrowing -->
- **`PermissionSetUser.ending_within(days)` / `#ending_soon?` / `#stale?(days)` / `.ended?(time)`** and
  **`Admin::AttentionItems.stale_days`** — the one window of "ending soon" (`ENDING_SOON_DAYS`, 7) and the one review
  threshold, read by Home, the People page, the end-date cell, the audit's `stale_assignments` and
  `StaleAssignmentAuditor`.
  <!-- pin: test/support/decision_parity/rules.rb#ending soon: the end-date cell, Home, the People filter and ending_within agree -->
- **`PermissionSet.in_hash_order`** (the order sets merge in), **`Operators::RuleColumn.names_for(model)`** (the
  columns a rule may compare), **`FiltersResponseAttributes.unconfigured_strategy`** (one lookup for the response
  filter and the attribute guard).
  <!-- pin: test/permission_forge/release_readiness/one_definition_guard_test.rb#one definition: the order sets merge in (PermissionSet.in_hash_order) -->
- **`PermissionForge::SchemaRead`, the one reader of a model's columns** (`@api private`). A read that answers "no"
  (not a column, no such table) reads the schema again once first — one metadata query, and `reset_column_information`
  only when the database's columns differ from what Rails holds; a name confirmed missing costs nothing afterwards
  until the table is read again, and a column that is there costs no query. Lists that build rows or reports, and the
  save of a rule, compare with the database (`verify: true`). `SchemaRead.rereads` counts the re-reads.
  <!-- pin: test/permission_forge/schema_freshness_test.rb#a name confirmed missing is not read again until the table is -->
- **Rule values are typed for PostgreSQL's `uuid`, `inet`, `cidr` and native enum columns, and for `json` / `jsonb`
  / array columns on every database** (`Operators::ValueCasters::PostgresqlTypes`, `ValueCasters::OPAQUE`). A `uuid`
  column takes the text of a UUID in either case and in each notation PostgreSQL reads (RFC 4122 8-4-4-4-12, in
  braces, after `urn:uuid:`, or the 32 digits without hyphens), normalised to RFC 4122 text; `inet` an IPv4 or IPv6
  address IPAddr reads, with an optional prefix length (no netmask, no zone); `cidr` the same with no bits set right
  of the prefix; a native enum (`CREATE TYPE … AS ENUM`) one of the type's labels exactly as the database has it, read
  from `pg_enum` once per process and type and read again once before a label is called missing
  (`SchemaRead.enum_label?`: a label `ALTER TYPE … ADD VALUE` added while the process runs); a model `enum` over a
  native enum column maps its label first. A `json`, `jsonb` or array column takes no value under any built-in
  operator but the null checks. `current_user` on a `uuid` column is the id where user ids are uuids. What this
  changes for existing rules is under **Changed**.
  <!-- pin: test/permission_forge/operators/value_typing_test.rb#a uuid column takes the text of a uuid, in any case and in each notation PostgreSQL reads, and nothing else -->
- **One schema per API answer.** `PermissionForge::Api::Schema` (`@api private`) declares the success envelopes
  (`single`, `collection` with `meta.pagination`, `list`), the error envelope `{error: {status, messages}}` (field →
  messages for 422, one sentence for 400, 401, 403, 404), the answers without a body, every serializer's keys and
  types, and what each endpoint answers (`Schema::ENDPOINTS`). The numeric ids of other PermissionForge records are
  marked `:foreign_identifier`; their value is unchanged.
  <!-- pin: test/permission_forge/api/envelope_schema_test.rb#every serializer's keys are its Api::Schema payload, and every payload has its serializer -->
- **Every API route, in its success and every error class, is asserted against the schema**
  (`api/envelope_schema_test.rb`, one test per verb and path, the catch-all included with `OPTIONS` and `TRACE`: 401
  refused or unset, 404 API off or unknown record, 403 tenant, lambdas or lock, 400 for an unreadable JSON, form or
  multipart body, 422), under the pseudo-locale `xx`.
  <!-- pin: test/permission_forge/api/envelope_schema_test.rb#every API route has an Endpoint, and every Endpoint a route -->
  <!-- pin: test/permission_forge/api/envelope_schema_test.rb#~answers the schema in its success and in every error class -->
- **The JSON samples of docs/admin-api.md are generated** by `bundle exec rake docs:api`
  (`PermissionForge::Docs::ApiSamples`) from the schema and the serializers; `docs/api_samples_test.rb` fails while
  the document is stale. The success samples show every key a permission set, a group and an audit event answer.
  <!-- pin: test/permission_forge/docs/api_samples_test.rb#the json samples of docs/admin-api.md are what the schema and the serializers render -->
- **Rule builder: the preview is the saved rule's sentence, from the server.** A new `GET …/rules/preview` renders the
  rule being built with the helper the Rules tab draws a saved rule with (`SentencesHelper#pf_rule_sentence`);
  `pf_admin.js` fetches it as the value, "the current user", the list, the range or "or empty" change, instead of
  rebuilding a value token in JavaScript (ticking "the current user" left the preview at "Only show Customers where
  Owner is …." until the rule was saved). Without JavaScript the preview changes on the builder's refresh, and the
  URL is a page of its own.
  <!-- pin: test/permission_forge/html/rule_builder_explanations_test.rb#the preview is the sentence the saved rule shows, one string from one helper -->
  <!-- pin: test/permission_forge/html/admin_behaviour_test.rb#the rule preview names the current user once it is ticked, without a doubled period -->
  <!-- pin: test/permission_forge/html/admin_behaviour_test.rb#pf_admin.js fetches the preview sentence as the value inputs change -->
- **`Operators::RuleProblem::REMEDIES` / `#remedy`** — what the admin changes to correct a rule that matches nothing,
  by kind (`:join`, `:path`, `:operator`, `:field`, `:value`); the taxonomy guard fails for a kind without one.
  <!-- pin: test/permission_forge/html/rule_builder_explanations_test.rb#the banner names the fix for each kind of problem, in every locale -->
  <!-- pin: test/permission_forge/operators/rule_problem_taxonomy_test.rb#every kind has a remedy, and every remedy is a kind with a fix sentence in every locale -->
- **Labels of stored names have one definition.** `Admin::FieldLabel` (a column, field or association name),
  `Admin::ModelLabel` (a model or Resource, and its plural) and `Admin::ActionLabel` (an action key) answer the host's
  own translation when it has one (`activerecord.attributes.*` / `activerecord.models.*`, through
  `human_attribute_name` / `model_name.human` with a sentinel default — Rails' humanized English fallback is not a
  translation), else the row's label, else the name verbatim, which the admin draws in `<code>`.
  `Admin::ErrorSentence` says a validation sentence from the gem's keys (`permission_forge.validations.attributes.*`,
  `full_message`), `Admin::Prefill` what a new-record form shows. Helpers `pf_field_label`, `pf_field_label_text`,
  `pf_action_label_text`; `pf_resource_label` / `pf_resource_plural` read `ModelLabel`.
  <!-- pin: test/permission_forge/admin/labels_test.rb#a field is labelled by the host translation, else the row label, else the name verbatim -->
- **`Admin::StateLabel`** (the one registry of the admin's state words and glyphs, `ui.states.<kind>.<state>`) and
  **`Admin::ActorLabel`** (how the admin names who made a change): internal.
  <!-- pin: test/permission_forge/html/state_rendering_test.rb#the Effective access legend words the states as its cells do -->
- **`PermissionForge::ParamShapes#pf_integer_param(key, default:, range:)`** — the one reader of a whole-number
  request parameter (a page, a page size, a count): the number when the value is one inside the range (digits or a
  JSON number), the default for every other shape (text, `2abc`, fractions, lists, objects, blanks, 0 and negatives
  below the range). The API's pagination reads `page` and `per_page` through it (see **Changed**), and so do the audit
  log's and the person list's page, the audit tab's `days` and the rule builder's `remove_step` (`ParamShapes.integer`);
  a static guard refuses `params[...].to_i` in the admin and the API.
  <!-- pin: test/permission_forge/controllers/param_shapes_test.rb#anything else is the default: 0 and negatives below the range, text, fractions, lists, objects, blanks -->
- **Every code sample in README.md and docs/ says what it is**: its fence carries `run` (a console sample the
  documentation app executes, `# => literal` asserted), `file=<path>` (a complete file written into that app) or
  `fragment`. A ruby block that rescues a denial error is held to the handler that works in a Rails 8 Turbo app.
  <!-- pin: test/permission_forge/docs/doc_blocks_test.rb#every ruby, erb and bash block in README.md and docs/ carries a marker and follows the rules -->
- **The documentation names only what exists** (`docs/references_test.rb`): links and anchors (GitHub links to
  this repository too, also those the code prints), options (`config.<name>`, `name = value`, a bare name shaped like
  one), `permission_forge:<task>` names (each documented with the environment variables it reads, `ACTOR` / `REASON`
  included), `PermissionForge::…` constants, and the defaults a sentence states.
  <!-- pin: test/permission_forge/docs/references_test.rb#every defined rake task is documented, with the environment variables it reads -->
  <!-- pin: test/permission_forge/docs/references_test.rb#every link to this repository the code prints names a file and anchor of it -->
  <!-- pin: test/permission_forge/docs/references_test.rb#every option the docs write as `name = value`, or as a bare `name` shaped like an option, is one -->
- **`bundle exec rake docs:configuration`** regenerates the Option reference of `docs/configuration.md` from the code
  (the Settings catalog's sections and order, `Configuration.new`'s defaults, `StrategyValues`' values; every public
  option has an entry); the suite fails while it is stale. Gem development only.
  <!-- pin: test/permission_forge/docs/configuration_reference_test.rb#the Option reference in docs/configuration.md is what the code generates -->
- **The admin's layout is measured in a browser**: `test/browser/layout_probe.js` renders every page, error state and
  flow of `test/support/preview_app.rb` at phone and desktop widths in en, sq and mk under Chrome (the `browser` CI
  job, non-required until green for a release); without a browser, `html/layout_lint_test.rb` checks placeholders,
  wide grids and scroll containers, and `html/admin_page_paths_test.rb` keeps the screen list complete (every GET
  route, every `422` render site).
  <!-- pin: test/permission_forge/html/admin_page_paths_test.rb#every GET route of the admin is reached by a screen -->
- **Scroll frames** (`pf_scroll_frame`, `.pf-scroll-x`) are regions a keyboard reaches (`tabindex="0"`, named for
  assistive technology) with shadows at the edges that show when there is more to the side.
  <!-- pin: test/permission_forge/html/layout_lint_test.rb#every wide grid is in a scroll frame that is reachable and named, on every screen -->
- **The suite proves the gem owns every key it renders.** The dummy app runs without `rails-i18n`, and
  `html/locale_leak_test.rb` renders every screen, re-rendered form, toast, CSV export and API error class under a
  pseudo-locale (`test/support/pseudo_locale.rb`): a word that is neither a translation nor host data fails.
  <!-- pin: test/permission_forge/html/locale_leak_test.rb#every screen shows only translated words and host data -->
- **Static lints for the admin's words.** `release_readiness/inflection_guard_test.rb`: no English inflection
  (`humanize`, `pluralize`, `to_sentence`, `full_messages`, `time_ago_in_words`, ...) and no Rails-core key family in
  `app/` or `lib/permission_forge/`; `i18n_test.rb`: a sq/mk value identical to English needs a reason, one pair
  of quotation marks per locale, one label per state; `release_readiness/column_default_prefill_test.rb`: no form
  pre-fills a string column default; `AdminPagesTest` lints every re-rendered form as it does every screen.
  <!-- pin: test/permission_forge/release_readiness/inflection_guard_test.rb#nothing in app/ or lib/permission_forge inflects English -->
  <!-- pin: test/permission_forge/release_readiness/column_default_prefill_test.rb#no new-record screen or re-rendered form pre-fills a text default -->
  <!-- pin: test/permission_forge/html/admin_pages_test.rb#markup is CSP-safe and namespaced, on every screen and every re-rendered form -->
- **Release-readiness guards.** `stored_data_fail_closed_test.rb` poisons every interpreted column of the eight models
  past validation (nothing raises or widens, the audit names the row); `one_definition_guard_test.rb` (G4) fails a
  re-derivation of a one-definition rule (`test/support/one_definition/*.rb`); `decision_parity_test.rb` (G5) checks
  that two surfaces answering one question agree; `schema_freshness_test.rb` (G6) alters a table while the suite runs;
  `services/rule_blame_property_test.rb` (G7) checks a denial's blame on generated cases; `changelog_pins_test.rb`
  ties every CHANGELOG bullet to its test.
  <!-- pin: test/permission_forge/release_readiness/stored_data_fail_closed_test.rb#PermissionSet: every interpreted column, poisoned past validation, never raises or widens -->
  <!-- pin: test/permission_forge/release_readiness/one_definition_guard_test.rb#a re-derivation is a hit (negative fixture) -->
  <!-- pin: test/permission_forge/schema_freshness_test.rb#every reader sees a column a migration added after the schema was read, without a reset -->
  <!-- pin: test/permission_forge/release_readiness/changelog_pins_test.rb#the guard reports what it should, on a fixture -->
- **Host model shapes, Rails' reader surface and hostile parameters are covered end to end.** `host_shapes_test.rb`
  runs every enforcement path on a namespaced model with a uuid primary key (`Billing::Invoice`) and one with
  `encrypts` and an `enum` (`PfEncryptedNote`); `concerns/masked_reader_surface_test.rb` calls every attribute-method
  pattern of the Rails in use on a hidden column (one that hands out the stored value must be a raw path
  `docs/masked-attributes.md` lists); `security/route_fuzz_test.rb` says what each hostile parameter must be read as
  and plays the uniqueness race; a canary watches the `default:` option of `human_attribute_name` / `ModelName#human`.
  <!-- pin: test/permission_forge/host_shapes_test.rb#Billing::Invoice: permission_scoped lists the rows the rule allows and no other -->
  <!-- pin: test/permission_forge/concerns/masked_reader_surface_test.rb#every pattern that returns the stored value of a hidden column is a documented raw path, and every documented raw path still does -->
  <!-- pin: test/permission_forge/security/route_fuzz_test.rb#~reads every shape of -->
  <!-- pin: test/permission_forge/rails_internals_canary_test.rb#human_attribute_name / ModelName#human: the default: option is answered when the host has no translation, the host's translation when it has one -->
- **`test/rls/rls_rule_parity_test.rb` has a case for every `Operators::RuleProblem` kind**: each compiles to `FALSE`,
  selects nothing in the app layer and hides every row under a real policy; the matrix covers `uuid`, `inet`, `cidr`,
  native enum, `jsonb` and `text[]` columns.
  <!-- pin: test/rls/rls_rule_parity_test.rb#every kind of rule the app layer matches nothing for has a parity case -->
- **`config.no_read_access_strategy`: record reads that need read access.** `:rules_only` (the default) keeps the
  record reads as they were: `find_by`, `find_by!`, `permission_scoped` and the `auto_query_scoping` default scope
  apply the rules of the user's entries, so a signed-in user with no entry for the model, or one without
  `read_access`, has no rules there and gets every row. `:deny` refuses them whole: for a signed-in user whose
  entries along the model's Resource chain do not all grant `read_access` (whatever took it — no grant, a Muting
  Permission Set, a Resource renamed off its model, a granting set whose conditions cannot be judged),
  `permission_scoped` and the default scope are `none`, and `find_by` / `find_by!` raise `NotAuthorizedError` for an
  existing record with one `failure_messages` entry from the locale (`permission_forge.denials.no_read_access`; en,
  sq, mk), `nil` / `RecordNotFound` for a missing one; each is an `access.denied` with reason `no_read_access`. View
  All and Modify All never stand in for read; with nobody signed in `nil_user_strategy` decides. One definition,
  `PermissionForge::RecordReadAccess`. A README checklist row, a Settings page row and a strategy value checked when
  set. The PostgreSQL RLS policies follow it: under `:deny` the SELECT / UPDATE / DELETE policies show a session user
  no row without read access to the table's Resource chain, read per statement as `ResourceChain.readable?` reads it
  (an active, unexpired assignment to an active granting set with an active Resource row for the model, every entry
  along the STI chain granting `read_access`, no Muting Permission Set taking it; a conditional set never grants read
  there, a conditional muting set always takes it — narrower, never wider); under `:rules_only` the policy is
  unchanged. The strategy is part of the policy digest, so `rls:status` reports `STALE` after it is switched until
  the next `rls:sync`. Part of `GENERATOR_VERSION` 7 (new in this release, so no further bump).
  <!-- pin: test/permission_forge/concerns/no_read_access_strategy_test.rb#no entry, :deny: no rows, find_by raises with the locale message, a missing record is still missing -->
  <!-- pin: test/permission_forge/concerns/no_read_access_strategy_test.rb#no entry, :rules_only: every read returns every row, as before -->
  <!-- pin: test/permission_forge/concerns/no_read_access_strategy_test.rb#STI: an unreadable base denies the subclass that grants read itself -->
  <!-- pin: test/permission_forge/release_readiness/stored_data_fail_closed_test.rb#~under no_read_access_strategy :deny, no poisoning widens a record read -->
  <!-- pin: test/rls/rls_read_access_parity_test.rb#a user with no entry for the model: every row under :rules_only, none under :deny, in both layers -->
  <!-- pin: test/rls/rls_read_access_parity_test.rb#read removed by a Muting Permission Set: none under :deny, in both layers -->
  <!-- pin: test/rls/rls_read_access_parity_test.rb#STI: a subclass entry without read hides its rows (and its subclasses) under :deny -->
  <!-- pin: test/permission_forge/services/rls_policy_generator_test.rb#the digest follows no_read_access_strategy, so rls:status reports the policy stale after it changes -->

- **`cache.settled`: what the cache store said after an erasure or a consent withdrawal.** `erasure.performed` and
  `consent.withdrawn` are written in the operation's transaction, before its cache work, so they record
  `cache_confirmed: nil`. A `cache.settled` event (category `system`, `subject_user_id`, `data.operation` `erasure` or
  `consent_withdrawal`, and the `Cache::Outcome`) now follows on the same `correlation_id` with the store's answer;
  inside a caller's transaction the work runs again after its commit, measured, and the event is written then (never
  after a rollback). A failed post-commit invalidation of an erased person leaves this trace
  (`cache_confirmed: false`), and its sentence says the store did not confirm it (en/sq/mk).
  <!-- pin: test/permission_forge/services/cache_settlement_outcome_test.rb#an erasure records what the store said in cache.settled, on the erasure correlation id -->
  <!-- pin: test/permission_forge/services/cache_settlement_outcome_test.rb#inside a caller transaction cache.settled is written after the commit, with the outcome then -->
  <!-- pin: test/permission_forge/services/cache_settlement_outcome_test.rb#a rolled-back erasure settles nothing -->
- **The route fuzz poisons each parameter alone, inside a valid request.** `security/route_fuzz_test.rb` poisoned
  every parameter at once, so a parameter read only when another is valid (`days` behind `tab=audit`,
  `rule[remove_step]` behind a rule form) was never reached. Per route it now poisons each parameter the controller
  reads (found in the source by `FuzzParams`: `params[...]`, the `pf_*_param` readers, permitted keys) one at a time
  inside each valid request of the route (`valid_contexts`), then each attribute of each attribute section, the API
  also as a JSON body with `null`; a guard fails when a parameter the engine reads is missing from the fuzz table.
  <!-- pin: test/permission_forge/security/route_fuzz_test.rb#every parameter the engine reads is in the fuzz table -->
  <!-- pin: test/permission_forge/security/route_fuzz_test.rb#every attribute section the engine reads has a valid request that reaches it -->
  <!-- pin: test/permission_forge/security/route_fuzz_test.rb#~answers each read parameter alone below 500 -->
- **Static guards: the cache report per method, integer parameters, warning severities.** The cache-report guard
  places each invalidation per method (a `Cache::Report` block, `cache_outcome`, or a method all of whose callers are
  measured) instead of exempting a whole file once it mentions `Cache::Report`, and also sees
  `regenerate_permissions`, `cache.delete` / `expunge_many` / `delete_matched` and `lib/permission_forge/admin`; a new
  guard refuses `params[...].to_i` and `.to_s.to_i` in the admin and the API; every `Warnings.emit` key has its
  severity, and a reason when it is not SECURITY, in the warnings channel test, whose needle also sees a logger's
  `error` / `add` / `fatal`.
  <!-- pin: test/permission_forge/release_readiness/cache_report_guard_test.rb#negative fixture: an unmeasured method in a file that measures elsewhere is a hit -->
  <!-- pin: test/permission_forge/release_readiness/integer_param_guard_test.rb#no request value is read with to_i -->
  <!-- pin: test/permission_forge/boot_warnings_channel_test.rb#every warning has its severity in SEVERITY, the one its site passes, and a reason when it is config -->
- **API: every reference to another record is answered by its uuid too.** Under `api_record_identifier = :uuid` the
  answers named the records they refer to by numeric id only — a Permission Set said `permission_set_group_id: 4` right
  after the PATCH that sent the group's uuid — so a client that only knows uuids could not follow them (field test
  round 8, D#29). Each such key is now followed by the record's uuid: `permission_set_group_uuid` (a Permission Set, a
  group member), `permission_set_uuid` (a Resource, a rule, an assignment) and `resource_uuid` (a field, an action, a
  rule), under either identifier setting; the `_id` keys keep their value and type. One declaration in the serializer
  layer (`Serializers::BaseSerializer.reference`), one query per reference for a page of records; `Api::Schema` types
  the new keys `:foreign_uuid`. The `_uuid` keys are answer-only: send the `_id` key to change a reference (it takes
  the uuid under `:uuid`, as before); a `_uuid` key sent back with a whole answer is ignored like any key the endpoint
  does not take, so such a PATCH stays idempotent and a stale copy cannot undo another admin's move.
  `user_id` (your user's key), a serializer of your own (`api_serializer_overrides`) and an AMS serializer are
  unchanged.
  <!-- pin: test/permission_forge/api/reference_uuids_api_test.rb#a set moved into a group by its uuid answers the group by its uuid too -->
  <!-- pin: test/permission_forge/api/reference_uuids_api_test.rb#every answer names the set, the Resource and the group it refers to by their uuids -->
  <!-- pin: test/permission_forge/api/reference_uuids_api_test.rb#a page looks the uuids up in one query per reference, however many rows it has -->
  <!-- pin: test/permission_forge/api/reference_uuids_api_test.rb#an answer sent back whole moves the set as its id key says, the same every time -->
  <!-- pin: test/permission_forge/api/reference_uuids_api_test.rb#a body with only permission_set_group_uuid changes nothing: the companion is answer-only -->
  <!-- pin: test/permission_forge/api/envelope_schema_test.rb#every foreign identifier is followed by the uuid of the same record, null where it may be null -->
- **`masked_attributes_nil_user_strategy = :hide_in_requests`: masked attributes are hidden in a web request with
  nobody signed in, and keep their stored values in jobs, rake, the runner and the console** (GitHub #11). Under
  `:bypass` a public page, a webhook, a controller that forgot authentication or a resolver that returns nil got every
  guarded attribute as stored, and nothing recorded it. The new value hides them there exactly as `:hide` does (the
  primary key and the raw paths untouched, the user model exempt for sign-in). "A web request" has one definition,
  `PermissionForge::WebRequest`: the engine puts `WebRequest::Middleware` at the top of the host's middleware stack
  (`config.app_middleware`; a middleware inserted above it with `insert_before 0`, as rack-cors documents, reads
  outside the request: the boot log names it, `web_request_middleware_above_hide` / `_record`, and
  `rake permission_forge:audit` lists it, `middleware_above_web_request`, info), which marks the request in `ExecutionState` slot `:pf_web_request` (execution scope, kept
  at the end of an executor run) until the response is finished (`rack.response_finished`, else when the body is
  closed; at once when the app raises) — so a middleware or a `before_action` that reads a model before sign-in counts,
  as do a job run with `perform_now` and a mail sent with `deliver_now` during the request; jobs run by a worker,
  Action Cable channel actions, rake, the runner, the console and `ActionController::TestCase` tests are outside.
  `Configuration#masked_attributes_without_user_for(klass)` (`:hide`, `:record` or `:bypass`) is the one decision
  behind `hide_masked_attributes_without_user_for?`; `hide_masked_attributes_without_user_in_requests?` says whether
  the strategy hides at least in requests. `MaskedAttributes.explain` adds `in_web_request`. The Settings page lists
  the three values with what each does (en, sq, mk). A record that read an attribute as hidden because nobody was
  signed in refuses a later write to that attribute as a masked write-back (`masked_write_protection`: `:skip` keeps
  the stored value, `:raise` raises; `write.masked_skipped` `detected_by: hidden_without_user`), so a webhook that
  normalizes `name` from its hidden value does not store `""`. Only an attribute that held a value when it was read
  counts (an empty column or an unfilled attribute of a new record takes a default or a fill-if-blank; a value
  submitted on a new record is kept from a normalizer or a default that reads it), and the attributes are forgotten
  on `reload`, not after a save. A deliberate overwrite of a value nobody could see (a change-email link
  with nobody signed in) is refused too, and logged once per attribute and process; a value derived for another
  attribute (`domain` from a hidden `email`) cannot be told apart: sign a system user in for such flows and for
  webhooks that normalize data.
  <!-- pin: test/permission_forge/concerns/masked_attributes_in_requests_test.rb#a value worked out from an attribute read as hidden with nobody signed in is not saved over it -->
  <!-- pin: test/permission_forge/concerns/masked_attributes_in_requests_test.rb#under masked_write_protection :raise such a write raises, and an attribute never read is written -->
  <!-- pin: test/permission_forge/concerns/masked_attributes_in_requests_test.rb#nothing real was hidden: a new record and an empty column take a default or a fill-if-blank -->
  <!-- pin: test/permission_forge/concerns/masked_attributes_in_requests_test.rb#a stored value read hidden is kept; overwriting it without a sign-in is refused, recorded and logged once -->
  <!-- pin: test/permission_forge/concerns/masked_attributes_in_requests_test.rb#the hidden reads are forgotten on reload, not after a save -->
  <!-- pin: test/permission_forge/concerns/masked_attributes_in_requests_test.rb#a value submitted on a new record is kept from a normalizer or a default that reads it hidden -->
  <!-- pin: test/permission_forge/web_request_test.rb#the boot check warns while the strategy depends on the request, naming what runs above -->
  <!-- pin: test/permission_forge/services/security_audit_test.rb#middlewares inserted above the request marker are an info, unless the strategy is :hide -->
  <!-- pin: test/permission_forge/concerns/masked_attributes_in_requests_test.rb#:hide_in_requests hides every guarded attribute in a web request with nobody signed in, before_action included -->
  <!-- pin: test/permission_forge/concerns/masked_attributes_in_requests_test.rb#:hide_in_requests hides a read in a middleware below WebRequest::Middleware, before any controller -->
  <!-- pin: test/permission_forge/concerns/masked_attributes_in_requests_test.rb#:hide_in_requests keeps the stored values outside a web request: a job, the console, a runner, rake -->
  <!-- pin: test/permission_forge/web_request_test.rb#the engine puts the middleware at the top of the host application's stack -->
  <!-- pin: test/permission_forge/web_request_test.rb#below the middleware the request is a web request, with its env, until the server closes the body -->
  <!-- pin: test/permission_forge/web_request_test.rb#a run completed inside the request does not end it -->
  <!-- pin: test/permission_forge/html/masked_nil_user_setting_test.rb#the Settings page lists bypass, hide_in_requests and hide, marks the current one and explains them in en, sq and mk -->
- **Under `:bypass`, a masked value returned in a web request with nobody signed in is recorded** (GitHub #11): the
  runtime audit event `field.unmasked_without_user` (group `:bypass`: published always, stored when
  `audit_runtime_events` includes `:bypass`) once per request per model and attribute — the model, the attribute, the
  request's method, path and endpoint, and its request id and IP as columns; never a value — for exactly the reads
  `:hide_in_requests` would hide; and one SECURITY warning per model and process in the log, naming the model, the
  attribute and the request (models by name; an `inspect` records nothing). With nobody listening and the group not
  stored, nothing is built or allocated: once the model has been warned about, `attributes` returns the stored hash
  as outside a request and a read pays a few lookups (in the gem's benchmark, 1,000 records of 8 columns: getters
  about 20% and `as_json` about 17% slower inside a request than in 0.14, about 5% outside one). Sentence in en,
  sq and mk.
  <!-- pin: test/permission_forge/concerns/masked_attributes_in_requests_test.rb#:bypass returns the stored values in a web request and publishes field.unmasked_without_user once per request per attribute -->
  <!-- pin: test/permission_forge/concerns/masked_attributes_in_requests_test.rb#field.unmasked_without_user is stored with the bypass group, never with a value -->
  <!-- pin: test/permission_forge/concerns/masked_attributes_in_requests_test.rb#a SECURITY warning names the model, the attribute and the request, once per model and process -->
  <!-- pin: test/permission_forge/concerns/masked_attributes_in_requests_test.rb#with nobody listening and the bypass group not stored, a read in a request builds nothing and allocates no more -->
  <!-- pin: test/permission_forge/concerns/masked_attributes_in_requests_test.rb#inspect in a request publishes nothing and warns nothing: a debugging read -->

### Changed

- **`config.preset = :strict` sets `masked_attributes_nil_user_strategy = :hide_in_requests`, and new installs get it
  from the generator** (it was in no preset, `Presets::OPT_IN`, which is now empty). Under the strict preset, or in a
  new install, a page that reads a masked model before anyone signs in (a tenant or subdomain lookup, a public sign-up
  page, a mail sent with `deliver_now`) reads hidden values; jobs and the console keep the stored values. `:hide`
  counts as closed (no `strict_overrides`). The library default stays `:bypass`. `rake permission_forge:audit` reports
  `:bypass` (`masked_nil_user_bypass`, medium) with `:hide_in_requests` as the remedy and its trade-off, and
  `:hide_in_requests` as `masked_nil_user_outside_requests` (info); `user_model_unmasked_without_user` covers both
  hiding values. **Opt out:** `config.masked_attributes_nil_user_strategy = :bypass`.
  <!-- pin: test/permission_forge/configuration_presets_test.rb#:strict sets masking with nobody signed in to :hide_in_requests; :hide counts as closed -->
  <!-- pin: test/permission_forge/configuration_presets_test.rb#a new install gets the safe subset explicitly and :strict offered, not active -->
  <!-- pin: test/permission_forge/services/security_audit_test.rb#masking with nobody signed in: :bypass is medium and recommends :hide_in_requests, which leaves an info -->
  <!-- pin: test/permission_forge/install/fresh_install_test.rb#a default install on integer user keys works end to end -->

- **A rule whose field name is not a column of its model does not save.** `PermissionSetRule` adds "names
  `onwer_id`, which is not a column of Customer" on `field_name` (en, sq, mk; it names the stored value, like the path
  message) when the Resource's model loads and the name is no column of its table — along `field_accessor_path` for a
  join rule — so the JSON API answers its field-keyed 422 instead of 201, and the admin shows the message. Checked for
  a new rule and when the field name, path, join type or resource changes, so an existing row stays editable in its
  other attributes (a stored `'filter'` join type and the admin's nil are one); saving compares the table's columns
  with the database (`RuleColumn.for_rule(rule, verify: true)`, one metadata query per model along the path), so a
  column a migration just added is accepted; skipped when the model cannot be loaded, its table does not exist or the
  path cannot be followed. Copying a Permission Set (or a group) copies such a rule as it is: leaving it out would
  widen the copy. **No opt-out:** the rule could only ever raise (and now matches nothing); write it past the model if
  you must.
  <!-- pin: test/permission_forge/models/permission_set_rule_column_test.rb#a field name that is no column of the model is refused on field_name -->
  <!-- pin: test/permission_forge/api/permission_set_rules_controller_test.rb#POST create answers 422 on field_name for a column the model does not have -->
  <!-- pin: test/permission_forge/models/permission_set_rule_column_test.rb#an existing row is checked only when what it names changes -->
  <!-- pin: test/permission_forge/models/permission_set_rule_column_test.rb#a column the process confirmed missing before a migration added it is accepted at save -->
  <!-- pin: test/support/decision_parity/rules.rb#the column-typo validation message names the stored value, like the path message -->
- **A join rule whose association path cannot be joined does not save.** `PermissionSetRule` adds "names ownr, which
  is not an association of Customer" on `field_accessor_path`, or why no join can be built through it (a polymorphic
  association, a class that cannot be loaded, a scope that takes the record — also along a `:through` —, a `:through`
  / `:source` / `inverse_of` naming nothing, an empty step in `parent..owner`; en, sq, mk;
  `Operators::RuleProblem#cause` / `#key`), so the JSON API answers its field-keyed 422 instead of 201. Checked for a
  new join rule and when its path, join type or resource changes (an existing row stays editable in its other
  attributes); a filter rule's path is never checked. Every association ActiveRecord joins is accepted
  (`Operators::RulePath` asks what `Associations::JoinDependency#build` asks; a canary watches it). Copying a
  Permission Set copies such a rule as it is. **No opt-out:** the rule could only ever raise (and now matches
  nothing).
  <!-- pin: test/permission_forge/models/permission_set_rule_path_test.rb#each cause has its own message -->
  <!-- pin: test/permission_forge/api/permission_set_rules_controller_test.rb#POST create answers 422 on field_accessor_path for an association the model does not have -->
  <!-- pin: test/permission_forge/models/permission_set_rule_path_test.rb#a path ActiveRecord cannot join is refused with its cause, and one it joins is accepted -->
- **A rule qualified with a name its query gives no table matches nothing, and is refused for a new or changed
  rule:** `nosuch.name`, the typo `customer.name`, a column of a join's ON clause (`supplier_id.id` on a rule joining
  `supplier`) and, on a filter rule, another model's table (`suppliers.name`: a filter rule compares its own table).
  They reached SQL as written and raised for every holder, also under `auto_query_scoping`. The audit
  (`missing_rule_columns`, `foreign_table_filter_rules`) and Home list stored ones. A join rule may still name a table
  its query joins itself or an alias its join gives (`parents_customers`). **Opt out:** use a join rule (`join_type` +
  `field_accessor_path`) for a column of another table.
  <!-- pin: test/permission_forge/models/permission_set_rule_column_test.rb#a qualifier naming no table is refused; a join rule may name a table or an alias its query gives -->
  <!-- pin: test/permission_forge/services/permission_rule_applier_test.rb#a filter rule qualified with a table of another model matches nothing in every gem-built query -->
  <!-- pin: test/permission_forge/services/permission_rule_applier_test.rb#a join rule qualified with a name the ON clause mentions, which is no table or alias, matches nothing -->
- **A rule value its column cannot hold is refused on save** (`field_value`: "is not a value Customer.supplier_id can
  hold"; the JSON API answers 422), for a new rule and when its value, operator, field name, path, join type or
  resource changes — `'5_id'` on an integer column, `'maybe'` on a boolean one, `'banana'` on a `uuid` one, a
  `between` bound or a list element the column cannot hold. Such a rule matched nothing for everyone it applies to. A
  rule saved before (or written past the model) stays editable in its other attributes, still matches nothing, and is
  still listed by the audit (`unusable_rule_values`) and on Home; a copy keeps its original's value. `current_user` is
  refused only where no id could be held (a boolean, date, address, json or enum column). **No opt-out:** the rule
  could only ever deny every record to its holders; saving it hid a lock-out behind a successful save.
  <!-- pin: test/permission_forge/operators/rule_problem_taxonomy_test.rb#unusable_value: a new rule is refused with the problem's message -->
- **What a rule or field row names is checked when it changes.** `operator` and `join_type` (`PermissionSetRule`) and
  `mask_strategy` (`ResourceField`, also when `mask_access` changes) are validated for a new row and when the
  attribute changes — as `field_name` and the association path are — so a row written before the check, or past the
  model (a rolling deploy, another application on the shared tables, a custom mask strategy since removed from the
  configuration), stays editable in its other attributes and can be switched off or renamed through the admin and the
  API. It matches nothing (a rule) or masks fully (a field) until it is fixed; the audit and the admin name it.
  **No opt-out:** a loosening (such rows could not be edited at all).
  <!-- pin: test/permission_forge/operators/rule_problem_taxonomy_test.rb#unknown_operator: a row written before the check stays editable in its other attributes -->
- **A rule whose field name is not a name** (a trailing or doubled dot) is listed by the audit under
  `missing_rule_columns` (High while held) instead of `unusable_rule_values`, and on Home. **No opt-out:** a report
  classification; the rule matched nothing before and after.
  <!-- pin: test/permission_forge/services/security_audit_test.rb#rules whose value the column cannot hold are reported as matching nothing -->
- **The admin's rule builder refuses a posted condition it does not know** ("Pick a condition from the list.")
  instead of silently rewriting it to "is" (`RuleFormInput` keeps the operator as posted); a saved rule's condition is
  kept as stored on its edit page, which says the rule matches nothing. **No opt-out:** the form offers only the
  conditions it knows.
  <!-- pin: test/permission_forge/html/broken_rules_admin_test.rb#a posted condition that is not one is refused, never rewritten to "is" -->
  <!-- pin: test/support/decision_parity/rules.rb#the operator is kept as posted, refused when it is none (no rewrite to equal) -->
- **A new record rule on a column that holds a secret is refused.** A rule whose column (after its association path,
  qualified or not) matches `config.rule_secret_column_patterns` — digests, tokens, `encrypted_*`, secrets, passwords,
  salts, API / private / access keys, OTP seeds — fails validation on create and when its column, path, join type or model changes
  (`names a column that holds a secret …`), and the admin's rule builder no longer offers such columns (except the one
  a stored rule already names). Rules stored before keep evaluating as they did and stay editable except their value
  and operator; the audit (`secret_rule_columns`) and Home list them. **Opt out:** `config.rule_secret_column_patterns =
  []` (or a narrower list).
  <!-- pin: test/permission_forge/models/permission_set_rule_secret_columns_test.rb#a new rule on a secret column is refused, with a message in every locale -->
- **`include_nulls` is off unless asked for — in code, through the JSON API and in the admin's rule builder alike.**
  The column default (`true`) made a rule created in code or through the API let the NULL rows through
  (`owner_id equal 5` also matched unassigned records) while the admin's builder started unchecked; the model now
  declares the default (`attribute :include_nulls, :boolean, default: false`; the install migration writes `false`
  too, and on an upgraded install the model's default wins over the column's). Rows already stored keep their value.
  **Opt out:** pass `include_nulls: true` (code, API) or tick "Also show records where … is empty" in the builder — per
  rule, as before.
  <!-- pin: test/support/decision_parity/rules.rb#include_nulls has one default: off in code, through the API and in the builder -->
- **The rule builder offers every column of the table along the path, `id` included** (flagged "no field row
  (ignored_fields)"), the same list the model's validation accepts (`RuleColumn.names_for`); a virtual field is never
  offered. A rule on `id` — the docs' own example — can be built and repaired in the admin again. **No opt-out:** the
  validation did not change; the admin stopped hiding columns it accepts.
  <!-- pin: test/support/decision_parity/rules.rb#the builder offers exactly the columns the model accepts, ignored_fields included and flagged -->
- **The rule builder only offers associations a join can be built through.** `Admin::ModelCatalog#associations` keeps
  the reflections `Operators::RulePath.unjoinable_cause` accepts: an association with a record-dependent scope, a
  broken `:through` / `inverse_of`, a polymorphic one or one whose class cannot be loaded is no longer listed (a path
  through it matched nothing and the model refused it on save). **No opt-out:** a rule through such an association
  could never match a record.
  <!-- pin: test/permission_forge/admin/services_test.rb#associations are the ones a join can be built through -->
- **RLS: `RlsPolicyGenerator::GENERATOR_VERSION` is 7** (5 in 0.14). A policy compiles every rule the application
  layer matches nothing for — every `Operators::RuleProblem` kind — to `FALSE`, where such rules raised during the
  sync or were skipped and left the policy wider than the application layer (a custom operator without SQL is still
  skipped and reported). It types `uuid` / `inet` / `cidr` / native enum / `json` / array values like the app layer,
  counts an assignment until its `expires_at` included (`>= now()`, as `PermissionSetUser.active_assignments`; it was
  `>`), computes `today` / `now` / `tomorrow` / `yesterday` per statement (frozen at the sync before), grants the
  bypass for View All alone (Modify All without it bypassed in the policy only), and only to a set without a condition as
  `PermissionSet.unconditional` reads it (`conditions_present_sql`): a set with only an end hour no longer bypasses
  the rules, and one whose condition texts are only blanks does. Existing installs see drift until they run `rake
  permission_forge:rls:sync`. **No opt-out:** a policy is never wider than the application layer; the old policies
  stay in force until the sync.
  <!-- pin: test/permission_forge/operators/rule_problem_taxonomy_test.rb#unknown_operator: a row written past the model is named, denies, is listed, compiles to FALSE -->
  <!-- pin: test/permission_forge/services/rls_policy_generator_test.rb#only unconditional sets grant the view_all bypass (consent guard) -->
  <!-- pin: test/permission_forge/services/rls_policy_generator_test.rb#view_all bypass branch checks granting and muting sets -->
  <!-- pin: test/rls/rls_rule_parity_test.rb#PostgreSQL's relative date words are read per statement by the app layer and by the policy -->
- **PostgreSQL: a `uuid`, `inet`, `cidr` or native enum value the column cannot hold matches nothing** where it raised
  `ActiveRecord::StatementInvalid` for every holder (`find_by`, `permission_scoped`, every query under
  `auto_query_scoping`) — `'banana'` against a `uuid` column, an address IPAddr cannot read against an `inet` column, an
  address with host bits against a `cidr` column, a word that is not a label against a native enum column. Such a rule
  is refused on save and listed by `rake permission_forge:audit` (`unusable_rule_values`, Medium while held) and on
  Home. **No opt-out:** a value PostgreSQL cannot read never matched a row; a custom operator (an injected
  `operator_registry:`) still receives the value as written.
  <!-- pin: test/permission_forge/operators/postgres_column_types_test.rb#'banana' against a uuid column matches nothing, is refused on save and is listed by the audit -->
  <!-- pin: test/permission_forge/operators/postgres_column_types_test.rb#each of these rules is named by RuleProblem and refused on save -->
- **PostgreSQL: a rule value the gem cannot type itself is asked of PostgreSQL, once per process** (a `CAST` in a
  savepoint, `ValueCasters::PostgresqlTypes::ReadBack`): date and time text in another notation than ISO 8601
  (`today`, `31 Jan 2026`) and every column type no caster knows that PostgreSQL can compare (`money`, `interval`,
  `macaddr`, ...; `xml`, `point`, `hstore` cannot: no value, only the null checks). A timeout is not kept as unreadable.
  What PostgreSQL reads is compared as written, as before; what it cannot read (`'banana'` for a date, `'noon'` for a
  time) now matches nothing and is refused on save — it raised for every holder of the rule, on every query, and failed
  `rake permission_forge:rls:sync`. `citext` is text. **No opt-out:** such a rule never matched anything; a custom
  operator still gets the value as written.
  <!-- pin: test/permission_forge/operators/postgres_column_types_test.rb#date text and types no caster knows are read back: what PostgreSQL cannot read matches nothing -->
  <!-- pin: test/permission_forge/operators/postgres_column_types_test.rb#a type PostgreSQL cannot compare takes no value: xml and point match nothing, the null checks work -->
  <!-- pin: test/permission_forge/operators/read_back_memo_test.rb#a timeout, a lock timeout or a lost connection denies one read and is asked again -->
- **PostgreSQL: a LIKE operator (`contains`, `starts_with`, ...) matches text columns only.** On an integer, decimal,
  boolean, date, `uuid`, `inet`, `cidr`, native enum, `json` or other non-text column it matches nothing and is refused
  on save — PostgreSQL has no LIKE for those, so the query raised for every holder (the RLS policy already compiled it
  to `FALSE`). MySQL and SQLite, which compare such a column's text, are unchanged. **No opt-out:** such a rule never
  matched anything.
  <!-- pin: test/permission_forge/operators/postgres_column_types_test.rb#LIKE matches text columns only: an integer, a date or a boolean matches nothing instead of raising -->
- **A rule on a `json`, `jsonb` or array column matches nothing under every built-in operator but `is_null` /
  `is_not_null`** — also an array or JSON literal that PostgreSQL used to compare as a whole document (`codes equal
  '{1,2}'`), and on MySQL and SQLite, where a `json` column was compared as text. **Opt out:** register a custom
  operator (`operator_registry:`), which receives the value as written.
  <!-- pin: test/permission_forge/operators/postgres_column_types_test.rb#a json or array column matches nothing under every built-in operator but the null checks -->
- **An explicit field row for a variant name decides that name within its Resource.** An `owner_uuid` row next to an
  `owner_id` row used to be OR-ed with the variant derived from `owner_id`, so an explicit Hidden `owner_uuid` read as
  Editable in either row order. Now the row the admin wrote wins, whichever row is older; a derived variant only fills
  a name no row of the resource has. Muting rows still mute their variants. The audit's `variant_rows_conflict` lists
  the pairs before you upgrade. **No opt-out:** the explicit row is what the admin wrote.
  <!-- pin: test/permission_forge/services/permission_hash_builder_test.rb#G5f: the owner_uuid entry is the explicit row when there is one, else the derived variant, in either order -->
- **A field variant gets a permission-hash entry only when the model has that name.** The default
  `field_variant_mappings` (`_id` → `_uuid`, `_cents` → base name) added an entry for every mapped name, so a
  `Customer` with an `owner_id` row and no `owner_uuid` column had an `owner_uuid` entry, which the admin's Effective
  access listed and counted. A variant is now added (and muted) only when the model has it: a column or `attribute`,
  an `alias_attribute`, a public reader or writer, or a declared virtual field; a model this app cannot load keeps
  every variant. The hash format is unchanged, with fewer keys:
  `permissions_hash_for(:Customer)[:fields][:owner_uuid]` is `nil` for a name the model lacks.
  `FiltersResponseAttributes` still filters such a key of a serializer's hash by the entry of its base field.
  **No opt-out:** none needed; if your code reads the entry of a computed variant, give the model the reader (or declare it
  in `extra_fields_for_permissions`).
  <!-- pin: test/permission_forge/field_variants_test.rb#the permission hash has entries for the real variants only -->
  <!-- pin: test/permission_forge/field_variants_test.rb#a response key that is a variant the model lacks follows its base field -->
  <!-- pin: test/permission_forge/admin/effective_access_test.rb#no variant field for a name the model does not have, in the engine or here -->
- **A grant counts only with the permission it depends on**, at read time as well as at save time: a field row with
  `edit_access` but no `read_access`, a Resource row with `edit_access` / `delete_access` but no `read_access` or
  `modify_all` without `view_all` (rows written past `ValidatesDependency`: SQL, an older version, another app) no
  longer grant the dependent permission, and `PermitsAttributes` keeps a key only where the field is readable and
  editable. The audit's `dependency_violations` lists such rows. **No opt-out:** the validation already forbade it.
  <!-- pin: test/permission_forge/services/permission_hash_builder_test.rb#resource flags count edit and delete only with read, Modify All only with View All -->
- **A broken activation condition is unjudgeable in every mode.** An IP entry that is not an address, a list of
  separators, one hour of the two, the same hour twice, or an hour outside 0–23 (stored past the validation) now makes
  a **muting** set apply to every request (it never applied: a lockdown written with newlines through the API muted
  nothing) and a **granting** set never pass, with or without a request context (a blank one let it grant). Called out: a granting set with **one hour of the two** used to pass (the
  hours were ignored) and now never does; a granting set with `start == end` never passed before either. IP lists
  written with newlines or spaces are now read entry by entry (they used to be one invalid entry). The audit's
  `incomplete_conditions` lists every such set — run `rake permission_forge:audit` before upgrading; the admin's
  Conditions tab and the API normalise the list on the next save. **No opt-out:** fix the condition on the set's
  Conditions tab.
  <!-- pin: test/permission_forge/conditional_sets_test.rb#a muting set with a broken condition applies in every mode; a granting one never passes -->
  <!-- pin: test/permission_forge/concerns/conditional_sets_per_context_test.rb#a granting set with a broken condition grants nothing, not even without a context -->
- **A Permission Set's activation conditions are validated on a new row or a changed condition**: an `allowed_ips`
  entry that is not an IP address or CIDR range, a window whose start equals its end, one hour of the two (en/sq/mk
  messages); the stored list is normalised to commas on save, a text of whitespace alone (any Unicode space) to nil (a
  row stored before keeps SQL's narrower reading); a copy keeps its original's. A row stored before the check stays
  editable in its other attributes. **No opt-out:** such a condition cannot be judged (see above).
  <!-- pin: test/permission_forge/models/permission_set_condition_rows_test.rb#a legacy row with a broken list stays editable until the list changes -->
  <!-- pin: test/permission_forge/models/permission_set_condition_rows_test.rb#a new row with the same start and end hour is refused -->
  <!-- pin: test/permission_forge/models/permission_set_condition_rows_test.rb#a condition text of whitespace alone is stored as nil, so Ruby and SQL read it the same -->
- **`PermissionSet#conditional?` and the `conditional` / `unconditional` scopes agree**: a text of blanks is no
  condition (`TRIM`), one hour of the two is one. Counts on pages and in the audit may change for such rows.
  **No opt-out:** two readings of one row.
  <!-- pin: test/permission_forge/models/permission_set_condition_rows_test.rb#conditional? and the SQL scopes agree: whitespace is no condition, one hour of the two is -->
- **The admin's condition sentence names a broken hour window as one** ("between 09:00 and 09:00 (a window nobody can
  judge — fix it on the Conditions tab)") instead of calling it overnight; the Conditions form refuses a start hour
  equal to the end hour (error keyed `:hours`). **No opt-out:** wording.
  <!-- pin: test/permission_forge/models/permission_set_condition_rows_test.rb#hours_window: none, a window, an overnight window, and the broken shapes -->
- **A mapped controller action no Permission Set manages is refused (403) unless `unconfigured_action_strategy = :allow`.** (issue #10)
  `unconfigured_action_strategy` defaults to `:block` (it was `:allow`), in `Configuration.new` and so in the `:compat`
  preset too. In a controller that includes `ControllerActionGuard`, an action that maps to a Resource no Permission Set
  manages, or a custom action no Permission Set manages, raises `ActionNotAuthorizedError` (reason
  `resource_not_managed_blocked` / `action_not_managed_blocked`, an `action.denied` event; 403 unless you rescue it)
  instead of running for every signed-in user — a new action nobody configured is refused until someone decides who
  may run it, as an unconfigured field already was. Unchanged: actions that map to no Resource are never checked, a
  request with nobody signed in follows `action_guard_nil_user_strategy`, `action_guard_bypass` and grants come
  first. Every refused request stores an `action.denied` audit event (the denied group is stored by default), so a
  page left unmanaged fills the audit log. `rake permission_forge:audit` lists the guarded actions this refuses
  (`action/unmanaged_actions_refused`, Low: per Resource not managed, then per custom action; with tenancy, each with
  the tenants that do not manage it), read from the routes whether or not `controller_action_discovery` is on — run it
  before the deploy; a CI step running it with `FAIL_ON=low` (or `info`) now fails on that finding. It cannot see a
  per-action `skip_before_action :pf_authorize_action!, only: …` (those actions are listed although they run), and
  `action/actions_not_checked` (Low) names the controller actions it could not judge (a controller that fails to load,
  a raising resolver or mapping). The admin's Actions tab says "Not managed — blocked until a set permits it", and its
  note and review say the first row opens an action to the people permitted. If you copied
  `config.unconfigured_action_strategy = :allow` from the 0.14 reference block of docs/configuration.md, remove it to
  get the new default. **Opt out:** `config.unconfigured_action_strategy = :allow` restores the 0.14 behaviour;
  it fails open, so the audit reports it (`config/unconfigured_actions_allowed`, Medium, and
  `action/unmanaged_actions_allowed`, Info, listing the actions it opens), the Settings page flags it and `:strict`
  counts it as an override.
  <!-- pin: test/permission_forge/controller_actions/guard_integration_test.rb#an action nobody lists is refused by default and runs under :allow -->
  <!-- pin: test/permission_forge/controller_actions/guard_integration_test.rb#a resource no Permission Set manages is refused by default and runs under :allow -->
  <!-- pin: test/permission_forge/configuration_test.rb#controller action options default to discovery off and block -->
  <!-- pin: test/permission_forge/services/security_audit_action_check_test.rb#guarded actions no Permission Set manages are listed as refused, per resource and per action -->
  <!-- pin: test/permission_forge/services/security_audit_test.rb#an explicit :allow for unconfigured actions is a medium finding -->
  <!-- pin: test/permission_forge/services/security_audit_action_check_test.rb#with tenancy, an action is listed with the tenants that do not manage it -->
  <!-- pin: test/permission_forge/services/security_audit_action_check_test.rb#controller actions the catalog could not judge are reported, and the rest still checked -->
  <!-- pin: test/permission_forge/html/action_discovery_test.rb#under :allow, review warns that the first row restricts the action -->
- **An unrescued denial answers 403 Forbidden instead of 500.** The engine registers
  `PermissionForge::Concerns::PermissionScopedFindable::NotAuthorizedError` and
  `PermissionForge::ActionNotAuthorizedError` in `config.action_dispatch.rescue_responses` as `:forbidden`, as
  ActiveRecord registers `RecordNotFound` as 404. In production Rails renders `public/403.html`, which Rails apps do
  not ship (an HTML request gets an empty 403 page until you add one; JSON gets `{"status":403,"error":"Forbidden"}`).
  Like every mapped exception, an unrescued denial is no longer reported to `Rails.error` as unhandled; it stays in
  the audit log (`access.denied`, `action.denied`). Request tests under `show_exceptions = :rescuable` get the 403
  instead of the raised error. A `rescue_from` in your controllers still decides first. **Opt out:** rescue the errors
  yourself, or set another status, e.g.
  `config.action_dispatch.rescue_responses['PermissionForge::ActionNotAuthorizedError'] = :internal_server_error`.
  <!-- pin: test/permission_forge/controllers/denial_status_test.rb#both denials are registered as 403 where ActionDispatch reads them -->
  <!-- pin: test/permission_forge/controllers/denial_status_test.rb#an unrescued row-rule denial answers 403 with an empty page, and JSON for a JSON request -->
  <!-- pin: test/permission_forge/controllers/denial_status_test.rb#a host rescue_from still decides, and reads the rule messages without parsing -->
- **Permission Set names are unique within a tenant, ignoring case and surrounding spaces.** The admin form already
  refused a second "Sales Team"; the console, seeds, services and the API created one silently, and both then showed
  as "Sales Team" in every picker. A new set or a rename to a name another set of the same tenant uses is now a
  validation error (`name_taken`). Two sets that already share a name stay valid until one of them is renamed. A
  clone without a name (`PermissionSetCloner`, the group clone, `POST …/clone`) gets a numbered copy name ("Sales
  Team (copy)", "Sales Team (copy) 2"). No migration: the check is a validation. **No opt-out:** give duplicates
  distinct names.
  <!-- pin: test/permission_forge/models/permission_set_name_uniqueness_test.rb#a second set with the same name is refused, whatever its case -->
  <!-- pin: test/permission_forge/models/permission_set_name_uniqueness_test.rb#two sets that already share a name stay valid until one is renamed -->
  <!-- pin: test/permission_forge/models/permission_set_name_uniqueness_test.rb#a clone without a name gets a numbered copy name instead of failing validation -->
- **Full access applies no personal-data masks.** `ResourceFieldGenerator.call(grant_all: true)`, and through it
  `Resource.grant_full_access!`, `Services::ResourceWithFieldsBuilder` and the admin API's `generate_fields` with
  `grant_all`, now create every field readable and editable in the clear, also the columns that match
  `gdpr_field_patterns` under `gdpr_defaults`. Before, those were created masked (a field test's Admin set read
  customer names as `G*************tion`). The recommended strategy is still stored in `mask_strategy` (with
  `mask_access: false`), so masking the field later uses it, and the fields are still flagged: `GdprFieldAuditor` and
  `rake permission_forge:audit_masks` report them as `unmasked_field`, the admin's Home lists them under "Privacy
  audit". (Without `grant_all`, see the next entry.) **Opt out:** generate without `grant_all` and open the other
  fields, or mask the reported fields afterwards (`resource.resource_fields.where(name: %w[name email]).find_each { |f|
  f.update!(mask_access: true) }`; the stored strategy applies).
  <!-- pin: test/permission_forge/services/resource_field_generator_gdpr_test.rb#grant_all true with gdpr_defaults true leaves the email field unmasked -->
  <!-- pin: test/permission_forge/models/resource_test.rb#.grant_full_access! applies no personal-data masks under gdpr_defaults -->
  <!-- pin: test/permission_forge/api/resources_controller_test.rb#POST generate_fields with grant_all applies no masks under gdpr_defaults -->
- **Generating fields without `grant_all` grants nothing — the personal-data columns included.**
  `ResourceFieldGenerator.call(resource:)`, the API's `POST …/generate_fields` without `grant_all` and the console
  used to create, under `gdpr_defaults`, the columns that look like personal data *readable and masked* while every
  other column was Hidden. They are now Hidden like the rest, with the recommended mask strategy on the row — the same
  row the admin's "Nothing" preset, "Add all new as Hidden" and bulk Hidden write. Rows already written are not
  changed. **Opt out:** to have them readable and masked, add them Read-only (the admin's Sync "Add all new as
  Read-only", bulk Read, or the field drawer: under `gdpr_defaults` a sensitive column granted Read-only starts
  Masked), or generate with `grant_all: true` and mask what the audit lists.
  <!-- pin: test/permission_forge/services/resource_field_generator_gdpr_test.rb#grant_all false with gdpr_defaults true grants nothing: the email field is Hidden, its strategy recorded -->
- **Generating fields on a Muting Permission Set writes the level chosen, and no row without `grant_all`.** Without
  `grant_all` the generator wrote, under `gdpr_defaults`, `read_access: true, mask_access: true` rows for the
  personal-data columns of a muting set — rows that *hide* those columns for the set's holders and force a mask — and
  an Unchanged row (every flag off) for every other column, where the admin's presets and bulk add write none.
  `ResourceFieldGenerator.call(resource:)` (the API's `generate_fields`, the console) now writes no row on a muting set
  (Unchanged mutes nothing, which is what no row means: `FieldLevel.row?`), and `grant_all: true` still writes the
  Hide rows. Rows already written are not changed (the audit's `dependency_violations` and Home list the privacy
  ones). **No opt-out:** a muting row written by a privacy default was a silent removal nobody chose, and the rows it
  no longer writes took nothing away.
  <!-- pin: test/support/decision_parity/fields.rb#(a) Customer, muting=true, gdpr_defaults=true, leave: presets, bulk and the generator write the same rows -->
  <!-- pin: test/permission_forge/services/resource_field_generator_test.rb#without grant_all a Muting Permission Set gets no rows at all, the timestamps included -->
- **Every field-creation path writes the same names and caps Editable alike.** The generator also writes rows for
  virtual fields under `extra_fields_default_access = :grant` (Hidden without `grant_all`, replacing the implicit
  grant), and Editable on a Resource without Edit is Read-only on every path, after the privacy default
  (`ManagedFields`, `FieldLevel.capped`). **Opt out:** give the Resource Edit first; `grant_all` keeps virtual fields readable.
  <!-- pin: test/support/decision_parity/fields.rb#(a) Editable on a Resource without Edit is Read-only on every path, and the privacy default does not mask it -->
  <!-- pin: test/support/decision_parity/fields.rb#(a) a declared virtual field gets the level chosen on every path under extra_fields_default_access = :grant -->
- **The admin's "Full access" masks nothing.** Adding a resource with the **Full access** preset, or Sync's "Add all
  new with full access", now gives every field Editable, also the columns that look like personal data under
  `gdpr_defaults` (the field test's `Customer.name` started Masked). Those columns keep the **Sensitive** badge and
  their recommended mask strategy, and Home's Privacy audit lists them as shown unmasked, with **Fix** and **This is
  intended**. **Read-only** (preset and Sync) still starts them Masked; the muting presets are unchanged. **Opt out:**
  add the resource with **Read-only** and raise the other fields to Editable, or set the reported fields to Masked
  from the Fields tab (bulk: filter **Sensitive**, select all, Set to Masked).
  <!-- pin: test/permission_forge/html/full_access_privacy_test.rb#the Full access preset masks nothing and keeps the recommended strategy -->
  <!-- pin: test/permission_forge/html/full_access_privacy_test.rb#sync: "with full access" masks nothing, "Read-only" masks the sensitive columns -->
- **Generated rows always carry the recommended mask strategy** of a sensitive column (`email` for `email`,
  `first1_last4` for `name`), also with `gdpr_defaults` off and also on a muting set, as the admin's rows already did;
  it is used only when someone masks the field. **No opt-out:** the flags are unchanged.
  <!-- pin: test/permission_forge/services/resource_field_generator_test.rb#without grant_all gdpr_defaults records the recommended strategy and grants nothing: every row Hidden -->
- **Generated fields give `created_at` / `updated_at` a row, at most read-only.** They were in the default
  `ignored_fields`, so they got no row and, under the default `unconfigured_field_strategy = :block`, every reader saw
  `null` timestamps. `ignored_fields` no longer lists them, and every path that generates rows (the generator,
  `Resource.grant_full_access!`, the API's `generate_fields`, the admin's presets, Sync and bulk add) gives them one
  through `TimestampFields`: on a granting set, read-only unmasked for a level that grants read, hidden otherwise; on
  a muting set, the level chosen. **What an existing install sees:** right after the upgrade the admin lists
  `created_at` / `updated_at` as not configured on every resource until its fields are synced. **Opt out:**
  `config.ignored_fields += %w[created_at updated_at]`.
  <!-- pin: test/permission_forge/services/resource_field_generator_test.rb#a user granted the generated fields reads the timestamps under :block, and cannot edit them -->
  <!-- pin: test/permission_forge/admin/column_fields_test.rb#a level that grants read gives the timestamps Read-only, never Editable or Masked -->
  <!-- pin: test/permission_forge/configuration_test.rb#has default ignored_fields -->
- **The GDPR audit, the security audit and the boot warning also count the columns your `filter_parameters` name.**
  While `filter_parameters_integration` is on (the default), a column the host's `filter_parameters` name
  (`api_token`, `license_key`, …) readable in the clear is reported as `unmasked_field` / `unmasked_personal_data`
  with the suggested strategy `full`, and named by the boot warning — as the admin's presets and Sync already masked
  it on Read-only. A String / Symbol entry names a column when a `_`-segment of it starts with the entry (`:otp`:
  `otp_secret`, not `footprint`; `:_key`: `api_key`, also `sort_key`); a Regexp matches as written. **Opt out:**
  `config.filter_parameters_integration = false`, or mark the field "This is intended" in the admin's privacy audit.
  <!-- pin: test/support/decision_parity/fields.rb#(b) the GDPR audit and the boot warning name exactly the columns SensitiveColumns matches, with its strategy -->
  <!-- pin: test/support/decision_parity/fields.rb#(a) a column named only by the host filter_parameters starts Masked on every path (Read-only, gdpr_defaults) -->
- **The boot warning about unmasked personal data counts the rows that reach someone.** `unmasked_gdpr_fields` used
  to name any row with `mask_access: false` — Hidden rows, switched-off rows, rows of a muting set. It now names a
  row that is readable in the clear, in effect, in a granting set (`ResourceField.exposing_in_clear`). **No opt-out:**
  a warning about a row that shows nothing was noise.
  <!-- pin: test/support/decision_parity/fields.rb#(b) the GDPR audit and the boot warning name exactly the columns SensitiveColumns matches, with its strategy -->
- **`email_address` is detected as an email.** `DEFAULT_GDPR_FIELD_PATTERNS` adds `email_address` and
  `*_email_address` (the column Rails 8's authentication generator creates) to the email pattern, so it is recommended
  and generated with the `email` strategy (`j***@example.com`) instead of `full` (it matched `address`). Log filtering
  is unchanged. Existing field rows are never rewritten (a row generated with `full` keeps the stricter mask); `rake
  permission_forge:audit_masks` suggests `email` for an unmasked one. Apps that set `gdpr_field_patterns` to their own
  hash keep their patterns; apps that merged into `DEFAULT_GDPR_FIELD_PATTERNS` get the new alternatives. **Opt out:**
  put a pattern ahead of the defaults: `config.gdpr_field_patterns = { /\Aemail_address\z/ => 'full'
  }.merge(PermissionForge::Configuration::DEFAULT_GDPR_FIELD_PATTERNS)`.
  <!-- pin: test/permission_forge/gdpr_default_patterns_test.rb#email_address is detected as an email, everywhere the patterns are read -->
- **The admin says a privacy flag may not be personal data.** Detection is unchanged (by column name, for every
  model: `name` on a company model is still flagged). The field drawer's recommendation now reads "Matches privacy
  pattern “name”, so it may be personal data", and Home's Privacy audit says that fields are flagged by column name
  and that **This is intended** takes a field that is fine unmasked off the list. **No opt-out:** wording only.
  <!-- pin: test/permission_forge/html/full_access_privacy_test.rb#a flag may not be personal data: the card says so, and This is intended clears it -->
- **A Muting Permission Set's column with no setting is "Unchanged" in the admin.** Its Fields tab counted such
  columns under "Not configured" next to an "Unchanged 0" chip, and their level control had no segment selected,
  although "Not configured · Mutes nothing" and Unchanged are one state. The row now starts on Unchanged (saving it
  still creates no field row), the muting Fields filters drop "Not configured", and the field drawer and "Across all
  Permission Sets" say Unchanged too (`FieldLevel.unconfigured_level`). A turned-off row keeps its saved choice and
  its "Turned off · Mutes nothing" badge. Granting sets are unchanged. **No opt-out:** wording and counts only.
  <!-- pin: test/permission_forge/html/field_test_round_three_admin_test.rb#in a Muting Permission Set a column with no setting is on Unchanged, counted under Unchanged -->
  <!-- pin: test/permission_forge/html/field_test_round_three_admin_test.rb#saving a muting column left on Unchanged creates no field row -->
  <!-- pin: test/permission_forge/html/state_rendering_test.rb#a column with no setting: Not configured on a granting set, Unchanged on a muting one, alike everywhere -->
- **The admin words each state one way.** Every field level, effective outcome, CRUD cell, action state, lock and
  actor kind renders from `Admin::StateLabel` (glyph and word together). Visible differences: "Across all
  Permission Sets" shows a muting set's Hide as "⊘ Hide" (was "Muted: hidden"), its Force mask with the strategy;
  the Effective access legend reads "⊘ Blocked" and "– No", as its cells do (was "Muted" / "Not given"); the Fields
  tab's filter for Hide reads "Hide" (was "Hidden"). Locale keys moved: `ui.levels.*` → `ui.states.field_level.*`,
  `ui.states.{granted,blocked,none}` → `ui.states.effective.*`, `people.effective_tab.hidden_by_muting` →
  `ui.states.effective.hidden_by_muting`, `audit_log.actor_types.*` → `ui.states.actor.*`, `ui.badges.locked` →
  `ui.states.lock.locked`, `shared.crud_cell.needs_read` → `ui.needs_read_first`; removed `ui.levels.muted`,
  `ui.badges.not_configured`, `ui.audit.system`, `people.effective_tab.legend_muted` / `legend_none`,
  `shared.across_sets.muted_hidden` and the level keys under `resources.fields_tab.filters`. **Opt out:** a host that
  overrides one of these keys in its own locale files renames it to the new key; the gem's own locales need nothing.
  <!-- pin: test/permission_forge/i18n_test.rb#one state, one label: no English label repeats within the label namespaces -->
  <!-- pin: test/permission_forge/html/state_rendering_test.rb#a column with no setting: Not configured on a granting set, Unchanged on a muting one, alike everywhere -->
- **Settings' health summary reads Home.** While Home lists items that need attention, the summary says how many
  ("Home lists 3 items that need attention.", with a link to Home) and no longer says the settings "look good"
  ("N settings are set as recommended" instead); "look good" is said only with no risky setting and nothing on
  Home — it said "7 settings look good" while Home warned that automatic query scoping leaves record rules to
  `find_by` / `permission_scoped`, which Settings now flags too. `unconfigured_field_strategy = :warn` is now a
  flagged row, as `:pass_through` was (it lets an unconfigured field through too). **No opt-out:** wording and a flag;
  nothing is enforced differently.
  <!-- pin: test/permission_forge/html/labels_and_attention_admin_test.rb#Settings never says the settings look good while Home lists items that need attention -->
  <!-- pin: test/permission_forge/html/admin_behaviour_test.rb#Settings warns about automatic query scoping while Home lists rules it leaves out -->
- **A host model, column, association or action without a translation is never inflected into English on a page in
  another language.** "Full address", "Created at", "Customers", "Archive" and "Supplier" on a Macedonian or Albanian
  page read `full_address`, `created_at`, "Customer records" (`permission_forge.ui.resource_plural`), `archive`,
  `supplier`, in every admin screen and in `Admin::ModelCatalog`'s labels (the rule builder, Sync, "Add resource"); an
  English page keeps Rails' own English for a column or action name ("Created at", `human_attribute_name`), and names
  a model by its constant. `ResourceAction#display_name` without a label is the key (Rails' English on an English
  page). **Opt out:** translate your models and columns (`activerecord.models.<model>` with `one`/`other`,
  `activerecord.attributes.<model>.<name>`, [docs/i18n.md](docs/i18n.md#your-models-and-columns-in-the-admin)) or give
  the row a label; there is no switch back to `humanize` on a page that is not English.
  <!-- pin: test/permission_forge/admin/labels_test.rb#a model is labelled by the Resource row, else the host translation, else the constant name; the plural likewise -->
  <!-- pin: test/permission_forge/admin/services_test.rb#labels are the host translation, else the stored name verbatim (Rails' English on an English page) -->
- **Every validation message of the gem's models is the gem's own, in the request's locale.** Rails' default messages
  (`uniqueness`, `length`, `numericality`, `presence`, `ValidatesDependency`, `HasUuid`) and the messages that were
  translated once at class load read from `permission_forge.validations.*` at validation time: `blank`, `taken`,
  `too_long`, `requires`, `permission_set.hours_range` ("must be between 0 and 23"), `resource.name_taken`,
  `permission_set_user.taken` ("already holds this Permission Set"), `permission_set_group_user.taken` ("is already a
  member of this group"). The English wording changes for the two assignment uniqueness messages (was "has already
  been taken") and the hours range (was "must be in 0..23"). The audit log's refused filters (`Audit::EventQuery`) say
  `validations.blank` / `validations.invalid`. **No opt-out:** these replace Rails-core keys that are English, or
  "Translation missing", in every host without rails-i18n.
  <!-- pin: test/permission_forge/html/locale_leak_test.rb#every API error class answers in the request language -->
- **A validation sentence in the admin names the attribute with the gem's label.** The uniqueness race flash and
  `Admin::ChangeSet::Invalid` say "Person already holds this Permission Set" (`Admin::ErrorSentence`), not Rails'
  `full_messages` ("User has already been taken"). **No opt-out:** `full_messages` is English without rails-i18n.
  <!-- pin: test/permission_forge/unique_conflict_test.rb#the real error of each indexed table is answered with the message its validation gives -->
- **The rule builder starts a new rule's name and blocked message blank** instead of the install migration's English
  column defaults, which admins of an Albanian or Macedonian admin saved for their end users; a rule left without a
  blocked message denies with `permission_forge.denials.rule_default` in the current locale (see
  `NotAuthorizedError#failure_messages` under Added). **Opt out:** write a `failure_message` on the rule; the stored
  English default of rules created before 0.15 stays until edited (docs/i18n.md
  [Column Defaults Are English](docs/i18n.md#column-defaults-are-english) has the one-liner that blanks them).
  <!-- pin: test/permission_forge/release_readiness/column_default_prefill_test.rb#no new-record screen or re-rendered form pre-fills a text default -->
  <!-- pin: test/permission_forge/concerns/permission_scoped_findable_test.rb#NotAuthorizedError#failure_messages are the denying rules' own messages, without parsing -->
- **`pf_user_option_label`** (the group "Add member" select) is `Admin::PersonLabel`'s answer: a formatter that
  returns blank falls through to the name as everywhere else in the admin (was "User #id"); the default
  `profile_builder` reads `name` raw-column-first (`PersonLabel.raw_value`) past a masked User model. **No opt-out:**
  one definition of a person's label.
  <!-- pin: test/permission_forge/helpers/application_helper_test.rb#pf_user_option_label falls through to the name when the formatter returns blank (Admin::PersonLabel) -->
- **Settings draws configuration values as `<code>`** (the enum pills, the key → value map, the default and the docs
  link's key); the locale keys `settings.row.default` and `settings.row.docs` became `default_html` and `docs_html`.
  **Opt out:** a host that overrode the two keys renames them.
  <!-- pin: test/permission_forge/html/locale_leak_test.rb#every screen shows only translated words and host data -->
- **Three placeholders are short hints**: `permission_forge.ui.search_people` and `home.index.search_placeholder`
  read "Name or email" (sq "Emër ose email", mk "Име или е-пошта"), the Home explanation moved to the new
  `home.index.search_help` under the search box, and `permission_set_rules.builder.message_placeholder` became
  `permission_set_rules.builder.message_help`, a hint under the blocked-message textarea. **Opt out:** a host that
  wants the old sentences overrides these keys in its own locale files (a placeholder longer than 40 Latin / 34
  Cyrillic characters clips on a phone).
  <!-- pin: test/permission_forge/html/layout_lint_test.rb#every placeholder fits a phone-width box in every locale -->
- **"Refresh cached permissions" says when it is needed.** The person page's menu read "Rarely needed: changes
  already apply immediately.", which is wrong with a per-process cache (a memory store) after a change from a
  console, runner or job: the process that made the change cleared only its own entries, and the server keeps the old
  permissions until they expire. It now says that (en, sq, mk), in the words `Cache::Outcome` reports.
  **No opt-out:** text only.
  <!-- pin: test/permission_forge/html/field_test_round_three_admin_test.rb#Refresh cached permissions says when it is needed, in every locale -->
- **"What people lose" (Remove, Remove all, a set's impact line) counts the resources in effect**
  (`Resource.in_effect`: active rows of an active set), not every active row. **No opt-out:** a label.
  <!-- pin: test/permission_forge/release_readiness/one_definition_guard_test.rb#one definition: the resources that count right now (Resource.in_effect), also for "what people lose" -->
- **Boot and configuration warnings reach the terminal where the log is not read.** Every boot/configuration warning
  of the gem (the per-process cache, conditional sets with an empty context, the API without authorization lambdas,
  unmasked GDPR fields, missing or stale RLS policies, `audit_events = false`, ...) goes through one emitter,
  `PermissionForge::Warnings.emit`: the log always; standard error as well in development and, outside test, in any
  process that is not a web server (a console, a runner, a rake task, a job worker) — once per warning per process,
  and not when the logger already writes to standard output or error. Before, only the development cache warnings
  reached standard error, and every SECURITY warning (a fail-open condition) was in the log alone. The warnings about
  the admin and the API stay in the log outside a server process (next entry). **No opt-out:** one line per warning per
  process, only where the log is not on the terminal; each warning names the setting that removes its condition.
  <!-- pin: test/permission_forge/boot_warnings_channel_test.rb#the emitter writes where the policy table says -->
  <!-- pin: test/permission_forge/cache_warnings_test.rb#development writes both warnings to standard error as well, once each -->
- **The warnings about the admin and the API are printed by the server, not by every runner.** HTTP Basic auth
  without credentials ("The admin UI will return 401 for all requests"), a shared Basic-auth login without
  `audit_actor_resolver`, an API-only host missing the admin's middlewares, tenantless admin access and the API without
  its authorization lambdas went to standard error in every `bin/rails runner`, rake task, console and `db:seed`, which
  serve no admin — and with the README's credentials set for the server only, the 401 sentence was untrue there.
  `Warnings.emit` takes `audience: :server` (beside `severity:`): such a warning goes to the log only outside a server
  process; the server prints it as before. Every other warning keeps reaching every process. A server process is now
  also one started by `unicorn` / `unicorn_rails` (`Unicorn::Launcher`), Passenger (`PhusionPassenger::App`), `falcon`
  (`Falcon::Command`), `pitchfork` or `rackup` (by program name: the name the process was started with,
  `Process.argv0`, which pitchfork's process titles do not change, or `$0`, which `bundle exec rackup` sets), as by
  `bin/rails server` and `puma`; a server started some other way is not recognised (docs/configuration.md "Where
  warnings appear"). In production these write
  every warning to the log only, as Puma's processes do (they wrote them to standard error), and a change their host
  controllers make reports `in_request: true` in its cache outcome (`Cache::Report.in_request?`). **No opt-out:** the
  log keeps every warning; a runner that must check the admin's setup reads it there.
  <!-- pin: test/permission_forge/install/runner_warnings_test.rb#bin/rails runner keeps the admin warnings off standard error; the log has them, the other warnings print -->
  <!-- pin: test/permission_forge/install/runner_warnings_test.rb#bin/rails server prints the admin warnings -->
  <!-- pin: test/permission_forge/boot_warnings_channel_test.rb#every warning has its audience in AUDIENCE, the one its site passes, and a reason when it is server -->
  <!-- pin: test/permission_forge/boot_warnings_channel_test.rb#a server warning is written where the server policy table says -->
  <!-- pin: test/permission_forge/boot_warnings_channel_test.rb#a server process is one bin/rails server or a web server command started -->
  <!-- pin: test/permission_forge/boot_warnings_channel_test.rb#a process the pitchfork or rackup command started is a server, by its original program name -->
- **Nothing is checked or logged while `bin/rails generate` or `destroy` boots the app.** The install generator boots
  the app before it writes the initializer and the migration that creates the audit table, and that boot logged six
  `[PermissionForge]` lines describing the defaults (the in-memory cache, HTTP Basic Auth without credentials, masking
  not complete) and told a fresh install to run `permission_forge:upgrade`. While a generator runs
  (`Warnings.generator_running?`: the `generate` / `destroy` command is loaded) the boot checks, their warnings, the
  missing-table check (the first audit event checks again), the "Added N GDPR patterns" line, `PermissionForge.configure`'s
  model-binding warning and the masking machinery keep quiet; `validate_gdpr_explicit_choice!` still raises.
  **No opt-out:** the next server, console or task boot checks and warns about the configuration the app has.
  <!-- pin: test/permission_forge/boot_warnings_channel_test.rb#nothing is written while a generator boots the app -->
  <!-- pin: test/permission_forge/engine_boot_paths_test.rb#BootChecks.run checks and logs nothing while a generator boots the app -->
  <!-- pin: test/permission_forge/audit/boot_warnings_test.rb#no missing-table warning while a generator runs; the first event checks again -->
- **The development masking note is written to standard error too** (with `auto_apply_masked_attributes = :auto` and a
  per-process or null cache store): it says the server re-reads the `Resource` names from the database in development
  and that production would mask a model first named in another process only after a restart. It was in the log only.
  **Opt out:** share the store (`config.cache_store = :file_store, "tmp/cache/store"` in development), list the models
  in `auto_apply_masked_attributes`, or include `MaskedAttributes` in the models with `auto_apply_masked_attributes =
  false` — each removes the condition, and the warning with it.
  <!-- pin: test/permission_forge/cache_warnings_test.rb#development writes both warnings to standard error as well, once each -->
- **The production boot warning about an in-process cache also covers a `:memory_store`.** It fired only for
  `cache_backend = :memory`; `cache_backend = :rails_cache` over a `Rails.cache` that is a `:memory_store` (or a
  `MemoryStore` instance as `cache_backend`) is as inconsistent across Puma workers and is now warned about too. The
  line reads "Using an in-process permission cache in production" (it said "in-process MemoryCache"): update a log
  alert that matches the old text. **Opt out:** use a store the workers share.
  <!-- pin: test/permission_forge/cache_warnings_test.rb#production gets the production warning, not the development one -->
  <!-- pin: test/permission_forge/cache_warnings_test.rb#production with a shared store does not warn -->
- **What the cache tasks print is one outcome.** `rake permission_forge:cache:clear`, `erasure` and
  `cleanup_expired_assignments` print through `RakeOutput` (see Added): "Cached permissions removed: yes (the cache
  store confirmed it)" and a "Cache scope" line that says what the clear means (a shared store: every process sees it,
  each user rebuilds on their next request; a per-process store: this process only), instead of "Cache cleared: true",
  "invalidated 1 user(s)" and a "The cache is cold" line followed by the per-process note it contradicted. Labels
  changed ("Audit log name labels cleared as actor: 2", one key per line). **No opt-out:** output only; the result
  Hashes and events are additive. A script that matched `Cache cleared: true` matches `Cached permissions removed:`.
  <!-- pin: test/permission_forge/tasks/cache_clear_task_test.rb#with ACTOR and REASON: every holder is invalidated, the event names the actor from rake -->
  <!-- pin: test/permission_forge/tasks/rake_output_test.rb#an erasure on an in-memory store says the running servers kept the cached permissions, in output and event -->
- **`DRY_RUN=1`, `yes` or `TRUE` now mean a dry run for `rake permission_forge:erasure` and `audit_events:purge`;
  only `false`, `0` or `no` executes.** The erasure took only the literal `true` as a dry run, so `DRY_RUN=1` (the
  purge's documented dry run) erased the person. Unset, each keeps its default: the erasure is a dry run, the purge
  deletes. **No opt-out:** a value other than an explicit false never deletes.
  <!-- pin: test/permission_forge/tasks/gdpr_erasure_task_test.rb#test DRY_RUN values other than an explicit false are a dry run -->
- **Service results gained keys (additive).** `ConsentWithdrawalHandler.call` answers the same keys for a real run and
  a dry run (the real run answered `{ revoked_sets:, invalidated: }` only; it now also answers `affected_sets`,
  `affected_assignment_count` and `dry_run: false`, and a dry run also answers `invalidated: false`), and both answer
  `cache`; `ExpiredAssignmentCleaner.call` answers `affected_user_ids`, `permission_sets` and `cache`;
  `DataSubjectErasure.call` answers `permission_sets`, `groups`, `events_scrubbed` and `cache` (`cache_cleared` kept);
  `BulkPermissionSetAssignment.call` and `PermissionCacheClearer.call` answer `cache`. See
  [GDPR data handling](docs/gdpr-data-handling.md). **No opt-out:** nothing was removed or renamed.
  <!-- pin: test/permission_forge/services/consent_withdrawal_handler_test.rb#a real run answers the keys a dry run answers -->
- **`rake permission_forge:audit` reports a per-process cache from the configured store.** `process_local_cache`
  (High, production) now asks the store the configuration builds (`cache_store.process_local?`), so `cache_backend =
  :rails_cache` over a `:memory_store` is reported too, not only `cache_backend = :memory`. **No opt-out:** a finding.
  <!-- pin: test/permission_forge/services/security_audit_test.rb#a process-local cache is flagged only in production -->
- **`rails -T` descriptions.** `permission_forge:audit` no longer says "Read-only": it changes no permission data and
  records the run in the audit log (`report.generated`); the report's footer says "No permission data was changed"
  and that the run is recorded (it said "Read-only: nothing was changed"). `permission_forge:cache:clear` says what it
  does first; the upgrade hint for 0.13 installs comes last. **No opt-out:** text only.
  <!-- pin: test/permission_forge/tasks/rake_output_test.rb#the audit task says it changes no permission data and records the run -->
  <!-- pin: test/permission_forge/tasks/rake_output_test.rb#the cache:clear description leads with what it does, the upgrade hint last -->
  <!-- pin: test/permission_forge/services/security_audit_test.rb#report counts, threshold filtering and renderings -->
- **The stale-assignment report and the admin agree on the threshold.** Without `THRESHOLD_DAYS` the rake task, and
  `Services::StaleAssignmentAuditor.call` without `threshold_days:`, now use `config.admin_stale_assignment_days`, as
  the Home Stale list, the person page and `rake permission_forge:audit` already did; they used a fixed 90 before.
  Nothing changes unless you set `admin_stale_assignment_days` to something other than 90. Callers that pass
  `threshold_days:` (the security audit does) are unaffected; `threshold_days: nil` now means the setting instead of
  raising. **Opt out:** run the task with `THRESHOLD_DAYS=90`, and call
  `Services::StaleAssignmentAuditor.call(threshold_days: 90)`.
  <!-- pin: test/permission_forge/services/stale_assignment_auditor_test.rb#the default threshold follows admin_stale_assignment_days -->
  <!-- pin: test/permission_forge/tasks/audit_rake_tasks_test.rb#stale_assignments without THRESHOLD_DAYS uses admin_stale_assignment_days -->
- **`rake permission_forge:audit` refuses a `FAIL_ON` it does not know.** A typo counted as `info` and failed the build
  on any finding; the task now prints the levels on stderr and exits 2 before the review runs (as `stale_assignments`
  does with a bad `THRESHOLD_DAYS`). Levels are read in any case (`FAIL_ON=HIGH` is `high`). **No opt-out:** a valid
  level reads as before; `FAIL_ON=info` keeps failing on every finding.
  <!-- pin: test/permission_forge/tasks/rake_output_test.rb#an unknown FAIL_ON stops before the review with exit 2 and the levels -->
  <!-- pin: test/permission_forge/tasks/rake_output_test.rb#FAIL_ON is read in any case -->
- **`rake permission_forge:audit_masks` names the Permission Set, the suggested strategy and what matched.** An
  unmasked field is reported once per set, and the lines looked like duplicates; "matches pattern 'first1_last4'"
  named the mask the pattern suggests, not the pattern. The lines now read `[UNMASKED] Customer.email (Permission Set:
  Support) — personal data, not masked (suggested strategy: 'email'; matches 'email')` and `[UNMAPPED] Customer.phone
  — personal data, no active ResourceField (suggested strategy: 'last4')` (plus `; matches '<pattern>'` or `; named by
  filter_parameters` where the finding records what matched); `unmasked_field` and `unmapped_column`
  findings gain a `pattern` key (the other keys are kept). A CI step that greps `[UNMASKED] Customer.name` still
  matches; one that matches the rest of the old line must change. **No opt-out:** match on `[UNMASKED]
  <Model>.<field>` (or read `Services::GdprFieldAuditor.call`'s Hash) instead of the whole line.
  <!-- pin: test/permission_forge/tasks/audit_masks_task_test.rb#prints one line per finding and exits 1 -->
  <!-- pin: test/permission_forge/services/gdpr_field_auditor_text_report_test.rb#keeps the start of the lines existing CI output already had, names the set and the suggested strategy -->
- **`rule/unenforced_rules` leaves out Resources named after no model.** A Resource named `Custmer` was listed under
  `integrity/unknown_models` and, with its rules, under `rule/unenforced_rules` (and Home's record-rules card) — there
  is no query to scope. Only Resources whose model the app can load (`Admin::ModelCatalog#find`) are listed there now.
  **No opt-out:** `integrity/unknown_models` still names the Resource.
  <!-- pin: test/permission_forge/admin/services_test.rb#rules of a Resource named after no model the app can load are not flagged -->
  <!-- pin: test/permission_forge/services/security_audit_integrity_check_test.rb#a Resource named after a constant that is no model with a table is a Resource for a model this app does not have -->
- **A missing column costs one metadata query per process, and a reset only after a real schema change.** The engine,
  the admin and the services read a missing name (a `_uuid` variant, a timestamp a model lacks, a declared virtual
  field) again through `SchemaRead` once per process: one metadata query, and a model reset only when the database's
  columns differ from Rails' (a migration while the process was up). Pages that list models (Sync, the rule
  builder) compare their columns with the database once per render; Home and the navigation read the schema cache. `FieldVariants` asks `FieldNames.declares?` plus
  `VirtualFields#include?` whether the model has a variant name. **No opt-out:** the alternative is the stale answer
  until the process restarts.
  <!-- pin: test/permission_forge/schema_freshness_test.rb#a missing name on an unchanged schema never resets the model -->
  <!-- pin: test/permission_forge/schema_freshness_test.rb#every reader sees a column a migration added after the schema was read, without a reset -->
- **The JSON API answers JSON only.** `GET /api/permission_sets.xml` (any extension but `.json`) answered the JSON list
  with a 200; it now names no endpoint and gets the API's JSON 404 (`No API endpoint answers this path and method`).
  No extension and `.json` answer as before. **No opt-out:** the API has no other format.
  <!-- pin: test/permission_forge/api/unmatched_routes_test.rb#an extension other than .json reaches no endpoint: the JSON 404 envelope -->
  <!-- pin: test/permission_forge/api/unmatched_routes_test.rb#.json and no extension still answer -->
- **Unrouted API calls answer the JSON 404 envelope.** Any other path or method under the API mount
  (`/api/unknown`, a `POST`, `PATCH` or `DELETE` on the read-only `audit_events`) answered Rails' HTML 404 page; it is
  now `{"error":{"status":404,"messages":"No API endpoint answers this path and method"}}`, after the same guards as
  every endpoint (a disabled API stays a bodiless 404, a refused `api_auth` a 401). **No opt-out:** an HTML page was no
  API answer.
  <!-- pin: test/permission_forge/api/unmatched_routes_test.rb#an unknown path or method under the API answers the JSON 404 envelope -->
  <!-- pin: test/permission_forge/api/unmatched_routes_test.rb#it runs api_auth first: an unauthenticated caller gets the 401, recorded like any API call -->
- **Every API 422 has one shape: field-keyed messages.** Input the API cannot read answered `messages` as one string
  (`"expires_at is not an ISO 8601 date or time"`, `"param is missing or the value is empty or invalid:
  permission_set"`, `"Invalid action: …"`), while a failed validation answered an object. Both are now an object that
  maps the field to a list of messages, keyed by the request parameter (`{"expires_at": ["is not an ISO 8601 date or
  time"]}`, `{"permission_set": ["is missing, empty or not an object"]}`, `{"bulk_action": ["must be assign or
  revoke"]}`) or `base` when the error names none (`generate_fields`' failure). The messages follow the request's
  locale. 401, 403 and 404 keep their string. **No opt-out:** a client that read the string reads
  `messages.values.flatten` instead. See [`docs/admin-api.md`](docs/admin-api.md#response-format).
  <!-- pin: test/permission_forge/api/permission_sets_controller_test.rb#a section that is not an object is a field-keyed 422, like a validation error -->
  <!-- pin: test/permission_forge/api/permission_set_users_controller_test.rb#an expires_at that is not ISO 8601 is a 422 and assigns nobody, single and bulk -->
- **An API `expires_at` given as a date means the end of that day.** `"2026-10-22"` on `POST …/users` and
  `POST …/users/bulk` is now 23:59:59.999999 of that day in `Time.zone`, as the admin's end-date presets and its custom
  date; it was the beginning of the day (00:00), so the assignment had ended when its last day started. A date and time
  (`2026-10-22T10:00`, with or without an offset) is read as before. **Opt out:** send the moment you mean,
  `2026-10-22T00:00`.
  <!-- pin: test/permission_forge/api/permission_set_users_controller_test.rb#a date alone is the end of that day, so today is accepted and lasts through it -->
  <!-- pin: test/permission_forge/api/permission_set_users_controller_test.rb#a date or a time without an offset is read in Time.zone -->
- **The API refuses an `expires_at` that is not after now.** A single assignment or a bulk `assign` with an end that
  has passed (`"2020-01-01"`, yesterday, a minute ago) created an assignment that granted nothing, answered 201/200. It
  is now a 422 (`{"expires_at": ["must be in the future"]}`) and nobody is assigned. A bulk `revoke` ignores
  `expires_at`, also one that is not ISO 8601 (a revoke removes the assignments whatever their end); the admin's Undo
  still restores a removed assignment with the end it had. **No opt-out:** such an assignment granted nothing.
  <!-- pin: test/permission_forge/api/permission_set_users_controller_test.rb#an expires_at that is not in the future is a 422 and assigns nobody, single and bulk -->
  <!-- pin: test/permission_forge/api/permission_set_users_controller_test.rb#a bulk revoke ignores an expires_at it cannot read -->
- **A refusing `api_auth` answers 401 Unauthorized instead of 403.** A wrong or missing token is a failed
  authentication: clients that refresh credentials on 401 did not on the 403. The body is
  `{"error":{"status":401,"messages":"Not authenticated"}}`, in the request's locale; the `api.auth_failed` event keeps
  its reason (`api_auth_denied`) and records `status: 401`. No `WWW-Authenticate` challenge is invented (the gem does
  not know your scheme): one your `api_auth` sets on `controller.response.headers` is kept. 403 now means an
  authenticated caller the authorization lambdas refuse, a lock, a missing tenant or `audit_log_authorization`.
  **No opt-out:** a client that treated 403 as "bad token" checks 401.
  <!-- pin: test/permission_forge/api/base_controller_test.rb#a WWW-Authenticate challenge set by api_auth is sent with the 401; none is invented -->
  <!-- pin: test/permission_forge/audit/admin_plane_events_test.rb#an API request api_auth refuses records api.auth_failed (401) with who the host knows -->
- **A 403 for a missing authorization lambda says so.** While `api_require_authorization` is on and
  `api_action_authorization` / `api_assignment_authorization` is unset, a change or an assignment answered "Action not
  authorized" / "Assignment not authorized", the same text as a real denial. It now names the missing option ("API
  changes need config.api_action_authorization; …"); a lambda's refusal keeps its message. **No opt-out:** a message.
  <!-- pin: test/permission_forge/api/base_controller_test.rb#a mutation refused because an authorization lambda is unset says which option is missing -->
- **`generate_fields` reads `grant_all` as a boolean.** Only the strings `"true"` and `"1"` granted: a JSON `true`
  (or `1`) answered 201 with fields without edit. `true`, `1` and the words `true`, `t`, `on`, `1` (any case) now
  grant; `false`, `0`, the words `false`, `f`, `off`, `0`, `null` and no `grant_all` do not — the one boolean reading
  of the admin and the API (`ParamShapes.boolean`); anything else (`"yes"`, `""`, `2`) is a 422
  `{"grant_all": ["must be true or false"]}` and creates no field. **No opt-out:** send one of the values above.
  <!-- pin: test/permission_forge/api/resources_controller_test.rb#POST generate_fields reads grant_all as a JSON boolean, 1 or their strings -->
  <!-- pin: test/permission_forge/api/resources_controller_test.rb#POST generate_fields refuses a grant_all it cannot read with a 422 keyed by grant_all -->
- **A bulk assignment that names nobody is a 422.** `POST …/users/bulk` without `user_ids` (missing, `[]`, `""` or
  only blanks) answered 200 with nothing done; it is now `{"user_ids": ["must name at least one user"]}`, on `assign`
  and `revoke`, and records no event, like the other 422s. Ids that name nobody are still reported in `skipped`.
  **No opt-out:** such a request did nothing.
  <!-- pin: test/permission_forge/api/permission_set_users_controller_test.rb#a bulk request that names nobody is a 422 keyed by user_ids, recorded like the other 422s -->
- **A bulk `user_ids` that is not a list is a 422.** `"user_ids": "1,3"` was read as one unknown id and answered 200
  `{"assigned": 0, "skipped": ["1,3"]}`; a string, a number or an object now answers
  `{"user_ids": ["must be a list of user ids"]}` and changes nothing. **No opt-out:** send a JSON list.
  <!-- pin: test/permission_forge/api/permission_set_users_controller_test.rb#a bulk user_ids that is not a list is a 422 keyed by user_ids and changes nothing -->
- **API: a value of the wrong shape for its attribute is a 422 keyed by it, never dropped or cast.** Every attribute
  section (`permission_set`, `resource`, `resource_field`, `resource_action`, `permission_set_rule`,
  `permission_set_group`) is read through one shape table, `PermissionForge::Api::InputShapes` (each attribute's shape
  from its column; the activation conditions folded in), and every wrong attribute of the request is named. Strong
  parameters dropped a list or an object sent for a scalar with a log line (`PATCH {"is_active": [false]}` answered 200
  with the set still active: a deactivation or revocation that did nothing), and ActiveModel cast the rest: `"nope"`
  read as `true`, a JSON `true` for a name stored `"t"`, `1.5` for a description `"1.5"`. A boolean now takes `true`,
  `false`, `1`, `0` and the words `true`, `false`, `t`, `f`, `on`, `off`, `1`, `0` in any case (`""` is no boolean);
  text a String; `null` is passed on (a nullable column is cleared, a NOT NULL one keeps its own 422). A rule's
  `field_value` takes a JSON number or boolean (stored as its text, `5` → `"5"`) and, under `in`, `not_in` and
  `between`, a list stored joined with commas (`["active", "lead"]` → `"active,lead"`: it was a 422 "can't be blank");
  `permission_set_group_id` goes on taking the group's id or uuid, `null` or `""` clearing it. Outside a section, a
  copy's `name` that is not text (`…/clone`; it became the default name) and a bulk `user_ids` element that is no id (it
  was left out) — an object, a list, a fraction, a boolean — are 422s too; a blank string beside an id is ignored, as
  Rails' own `collection_singular_ids=` ignores it (a form built with `collection_check_boxes` sends one), and a JSON
  `null` in the list is removed by Rails' parameter parsing before the API reads it. The admin reads its flags the same way (the field drawer, a group, an action, the set
  editor): a crafted `group[is_active]=nope` switched the group on; it now goes back with "is_active must be true or
  false. Nothing was changed." A static guard keeps `.permit` out of the API controllers. **No opt-out:** send each
  attribute in its shape (docs/admin-api.md "Attribute shapes"); a dropped or miscast value was a silent no-op or an
  inverted flag.
  <!-- pin: test/permission_forge/api/input_shapes_test.rb#a list, an object, an unknown word, a fraction or "" for a boolean is a 422 keyed by it and changes nothing -->
  <!-- pin: test/permission_forge/api/input_shapes_test.rb#true, a number, a list or an object for a text attribute is a 422 keyed by it; nothing is renamed -->
  <!-- pin: test/permission_forge/api/input_shapes_test.rb#a list for field_value under in, not_in or between is joined with commas -->
  <!-- pin: test/permission_forge/api/input_shapes_test.rb#a copy name that is not text is a 422 keyed by name, and nothing is copied -->
  <!-- pin: test/permission_forge/api/input_shapes_test.rb#a bulk user_ids with an element that is no id is a 422 keyed by user_ids, and nobody is assigned -->
  <!-- pin: test/permission_forge/api/input_shapes_test.rb#a bulk user_ids holding a blank string beside an id ignores the blank, as Rails does -->
  <!-- pin: test/permission_forge/api/input_shapes_test.rb#no .permit in the API controllers outside pf_record_attributes -->
  <!-- pin: test/permission_forge/security/route_fuzz_test.rb#~answers a wrong shape of each section attribute with a 422 keyed by it -->
  <!-- pin: test/permission_forge/html/admin_boolean_params_test.rb#a group flag the admin cannot read is a flash, and the group is unchanged -->
- **A single assignment or membership with an unusable `user_id` is a 422 keyed by `user_id`.**
  `POST …/permission_sets/:id/users` and `POST …/permission_set_groups/:id/users` answered 404 `"Record not found"`
  for a missing `user_id`, for one that is not an id (`"abc"`, `[2]`) and for one that names nobody, which read as if
  the set or the group were wrong. They now answer `{"user_id": ["is missing"]}`, `["is not a user id"]` or
  `["names nobody who can be assigned"]`, after the authorization lambdas, and assign nobody. An unknown id and
  someone `user_list_resolver` leaves out read the same, as in a bulk request's `skipped`; a 404 now always means the
  set or the group in the path. **No opt-out:** a client that treated that 404 as "no such person" reads the 422.
  <!-- pin: test/permission_forge/api/permission_set_users_controller_test.rb#a missing or malformed user_id is a 422 keyed by user_id, on a set that exists -->
  <!-- pin: test/permission_forge/api/permission_set_group_users_controller_test.rb#a missing, malformed or unknown user_id is a 422 keyed by user_id, on a group that exists -->
- **An unknown `permission_set_group_id` is a 422 keyed by `permission_set_group_id`.** A value that names no group of
  the current tenant was a validation error under `permission_set_group`; the API now answers
  `{"permission_set_group_id": ["…"]}`, the parameter the request sent, before anything is saved. **No opt-out:** a
  client that read `messages.permission_set_group` reads `messages.permission_set_group_id`.
  <!-- pin: test/permission_forge/api/record_identifier_test.rb#a permission_set_group_id that names no group is a 422 keyed by it -->
- **A request body the API cannot parse is a 400 in the API's envelope.** Invalid JSON sent as `application/json`
  answered Rails' own `{"status":400,"error":"Bad Request"}` (or raised where exceptions are not shown); it is now
  `{"error":{"status":400,"messages":"The request body could not be read. …"}}`, in the `Accept-Language` locale.
  Rails parses the body before `api_auth` runs, so this 400 can come before a 401; a disabled API stays a 404.
  **No opt-out:** the envelope is the API's.
  <!-- pin: test/permission_forge/api/base_controller_test.rb#a body that is not valid JSON is a 400 in the API envelope, in the Accept-Language locale -->
  <!-- pin: test/permission_forge/api/base_controller_test.rb#a body that is not valid JSON on a disabled API stays a bodiless 404 -->
- **A `per_page` or `page` the API cannot read is the default, not 1.** `per_page=abc`, `0` or a negative number gave
  pages of one row; anything that is not a positive whole number is now `api_default_per_page` (a `page`, the first
  page). The `api_max_per_page` cap is unchanged. **No opt-out:** `meta.pagination` says what was used.
  <!-- pin: test/permission_forge/security/pagination_limits_test.rb#a per_page of 0, a negative one or one that is not a number is the default page size -->
  <!-- pin: test/permission_forge/security/pagination_limits_test.rb#a page that is not a positive whole number is the first page; the max clamp stays -->
- **An API clone without a name is named as the admin's Duplicate names it.** `POST …/permission_sets/:id/clone`
  and `POST …/permission_set_groups/:id/clone` named the copy `"<name> (Copy)"` in English; they now use
  `permission_sets.copy_name`, `"<name> (copy)"` in the request's locale (`(kopje)`, `(копија)`), a set's copy
  numbered when taken, as the admin and the cloners do. **Opt out:** send `name`.
  <!-- pin: test/permission_forge/api/permission_sets_controller_test.rb#POST clone without a name names the copy as the admin does, numbered when taken, in the request locale -->
- **`config.preset = :strict` sets `no_read_access_strategy = :deny`.** Under the strict preset a signed-in user
  whose Permission Sets do not grant Read on a model finds none of its records: `permission_scoped` and auto-scoping
  return no rows (associations and `belongs_to` presence checks included), `find_by` raises `NotAuthorizedError`.
  Give each role Read on the models its pages and validations load. The library default is unchanged. **Opt out:** `config.no_read_access_strategy = :rules_only`.
  <!-- pin: test/permission_forge/concerns/no_read_access_strategy_test.rb#the library default is :rules_only, the strict preset :deny -->
  <!-- pin: test/permission_forge/configuration_presets_test.rb#:strict closes exactly the README hardening checklist -->

- **One assignment's change says what the cache store confirmed, as a bulk revoke does.** Assigning, changing the end
  date, keeping, removing, restoring and undoing one person's assignment in the admin, and saving a batch of edits
  (Review and save, a field's drawer), were announced as done whatever the store answered; with the store down the
  toast is now an alert that adds "The cache store did not confirm that the cached permissions were cleared: the old
  permissions may stay in use until the cache lifetime ends." (`flash.cache_not_confirmed`, en/sq/mk), and on a
  per-process store every such toast ends with `flash.cache_process_local`. Group membership changes no cached
  permissions and reports none. **No opt-out:** a toast's wording; share the cache store to drop the per-process
  sentence.
  <!-- pin: test/permission_forge/html/assignment_cache_outcome_test.rb#removing one assignment with the store down is an alert, and still removes it -->
  <!-- pin: test/permission_forge/html/assignment_cache_outcome_test.rb#saving batched edits with the store down is an alert -->
- **`POST` and `DELETE …/permission_sets/:uuid/users` answer the cache outcome.** The single grant answers
  `{ "data": {…}, "meta": { "cache": { "confirmed", "process_local", "in_request", "unconfirmed" } } }` (201), as the
  bulk endpoint answers `cache`; the single revoke answers 200 with the removed assignment and the same `meta.cache`
  (through 0.14.x a 204 without a body). Declared in `Api::Schema` (`single_with_cache`). **No opt-out:** a client
  that requires 204 must accept 200 (every 2xx is success); `meta` is additive.
  <!-- pin: test/permission_forge/api/assignment_cache_outcome_api_test.rb#a single revoke with the store down answers that nothing was confirmed -->
  <!-- pin: test/permission_forge/api/assignment_cache_outcome_api_test.rb#a single grant answers the cache outcome -->
- **More warnings are SECURITY warnings.** A warning means access wider than configured, or a change unrecorded, and
  now says so (`[PermissionForge] SECURITY warning:`) for: a model loaded with another `tenant_model` (or none) than the
  configuration's; auto-applied masking not complete at boot, a masking token the store did not take, a store that
  fails the masking sync, and a sync that raised (it was a bare `logger.error`); the production per-process cache and
  the production masking that cannot be announced (their `WARNING:` prefix is gone); `database_row_level_security` on
  an adapter that is not PostgreSQL; the audit table that cannot be checked (a bare `logger.warn` before). A log alert
  that matched `WARNING: Using an in-process permission cache` matches `Using an in-process permission cache`.
  **No opt-out:** log text and severity; each warning names the setting that removes its condition.
  <!-- pin: test/permission_forge/model_bindings_test.rb#a tenant_model mismatch is a SECURITY warning; a user_class one is not -->
  <!-- pin: test/permission_forge/boot_warnings_channel_test.rb#every warning has its severity in SEVERITY, the one its site passes, and a reason when it is config -->
- **Inside a caller's transaction, a consent withdrawal and the expired-assignment clean-up report a pending cache
  outcome.** They reported the outcome measured before the commit as confirmed, while the bulk assignment and the
  erasure reported `confirmed: nil`. "Deferred" has one reading now, `Cache::Report#deferred?` (a transaction was open
  when the work was measured): `cache[:confirmed]` and `invalidated` are `nil` there, as is
  `cleanup.expired_assignments`' `invalidated`. **No opt-out:** the answer is only known at the commit; `cache.settled`
  records it for the consent withdrawal.
  <!-- pin: test/permission_forge/services/cache_settlement_outcome_test.rb#inside a caller transaction a consent withdrawal reports deferred, not confirmed -->
  <!-- pin: test/permission_forge/services/cache_settlement_outcome_test.rb#inside a caller transaction the clean-up reports deferred, not confirmed -->
- **The audit log's page reads like every page parameter.** A whole number past the last page (`page=99999…`, 40
  digits) is the last page, as `page=99` was; it was the first. **No opt-out:** a page that does not exist was never
  meant.
  <!-- pin: test/permission_forge/release_readiness/integer_param_guard_test.rb#the audit log reads its page with the one reader: a number past the last page is the last page -->

- **A rule comparing a value with an attribute declared with `encrypts` is refused, and a stored one is named.**
  Active Record encryption keeps the column's name and stores the ciphertext in it; a rule compares the column in raw
  SQL, so `phone equal '+1 555 0100'` compared the plaintext with the ciphertext — deterministic encryption included
  (Active Record encrypts a value only in `where(attribute: value)`) — and silently matched nothing (field test round 7,
  E#73). Every built-in operator that takes a value now matches nothing on such a column in the application layer and in
  the RLS policy (version 7 compiles it to `FALSE`), and `PermissionSetRule` refuses a new rule — or a change of its
  column, path, join type or resource, or of its operator off the null checks — on `field_name` ("names phone, an
  encrypted attribute of Customer: the database holds its ciphertext, so a rule can only check whether it is empty";
  en, sq, mk; the JSON API answers 422). `is_null` / `is_not_null` keep working: the ciphertext is NULL exactly when the
  value is. A rule saved before the host encrypted the attribute stays editable in its other attributes (a copy keeps
  it as it is), the audit lists it as `encrypted_rule_columns` (High while people hold the set) and Home under "Rules
  that match nothing" (`Operators::RuleProblem` kind `:encrypted_column`; one reader of the declarations,
  `PermissionForge::EncryptedAttributes`, a canary watches `encrypted_attributes`). The column is found wherever the
  rule reaches it: in any table its query joins — an alias (`twins_notes.body` on a self-join), a `has_many :through`'s
  join table, a table a default scope or a host's join brings in (each name the query gives a table is resolved to that
  table, `Operators::RuleSources.tables`, and to every loaded model on it, `EncryptedAttributes.models_on`; a name no
  loaded model is on counts as encrypted when any model along the rule's path encrypts a column of that name) — and
  under single-table inheritance (a column is encrypted when the
  class, its base class or any loaded class of the hierarchy on the same table encrypts it — a subclass's `encrypts`
  also refuses a rule on its parent, and Rails' own answer for the parent depends on load order; a class not loaded yet
  is not seen, so `rake permission_forge:audit`, which runs without eager loading, loads the application's models
  first, through the admin's model list's one definition, `Admin::ModelCatalog.eager_load_app_models`). Under
  `support_unencrypted_data` such a rule used to match the rows still stored in plaintext; it no longer does.
  **Opt out:** compare a deterministically encrypted attribute through a custom operator whose strategy calls
  `query.where(attribute => value)` (a custom operator gets the value as written).
  <!-- pin: test/permission_forge/models/permission_set_rule_encrypted_column_test.rb#a new rule comparing a value with an encrypted attribute is refused on field_name, with a message in every locale -->
  <!-- pin: test/permission_forge/models/permission_set_rule_encrypted_column_test.rb#a stored one matches nothing, is named, and stays editable in its other attributes -->
  <!-- pin: test/permission_forge/models/permission_set_rule_encrypted_column_test.rb#it is checked again when its column changes or its operator moves off the null checks -->
  <!-- pin: test/permission_forge/operators/rule_problem_taxonomy_test.rb#encrypted_column: a row written past the model is named, denies, is listed, compiles to FALSE -->
  <!-- pin: test/rls/rls_rule_parity_test.rb#a rule on an encrypted attribute: the null checks agree, every other built-in operator matches nothing -->
  <!-- pin: test/permission_forge/models/permission_set_rule_encrypted_reach_test.rb#a stored one through the alias matches nothing, never the row it should hide, and is reported -->
  <!-- pin: test/permission_forge/models/permission_set_rule_encrypted_reach_test.rb#an alias that cannot be resolved counts as encrypted when a model along the path encrypts the column -->
  <!-- pin: test/permission_forge/models/permission_set_rule_encrypted_reach_test.rb#a stored one on the join table matches nothing, never the row it should hide, and is reported -->
  <!-- pin: test/permission_forge/models/permission_set_rule_encrypted_reach_test.rb#a table a default scope joins is seen by the applier: the rule matches nothing -->
  <!-- pin: test/permission_forge/tasks/audit_rake_tasks_test.rb#the audit loads the application models before it reviews -->
  <!-- pin: test/permission_forge/models/permission_set_rule_encrypted_reach_test.rb#a rule on the base class is refused, and a stored one matches nothing for the base and the subclass -->
- **The default `profile_builder` leaves out an attribute the user model encrypts.** The profile is cached with each
  person's permission hash, in the cache store (Redis, Solid Cache, a file or memory store). With `encrypts :email` (or
  `:name`) on the user model, the default builder stored the ciphertext JSON there before 0.15; reading it decrypted
  would put the plaintext in the cache store. `permissions_hash[:profile][:email]` and `[:name]` are now `nil` for an
  encrypted attribute (an encrypted `email` gives way to a plain `email_address`), and so is a name or email the model
  composes in a reader while it encrypts any attribute a name or email is read from (`name`, `full_name`,
  `display_name`, `first_name`/`last_name`, `firstname`/`lastname`, `email`, `email_address`: such a reader would hand
  over their plaintext; an encrypted attribute the label never reads is not looked at); the admin's labels, which are
  never cached, still read them decrypted (`Admin::PersonLabel`, `decrypt: false` for the profile). The generated
  initializer no longer sets `profile_builder`: the line is a commented example, which calls the public readers (they
  decrypt), so a new install uses this default; an initializer generated before keeps its own lambda, which does the
  same: remove the line to get the default. **Opt out:** set a `config.profile_builder` of your own that returns what the cache store may hold.
  <!-- pin: test/permission_forge/admin/encrypted_people_test.rb#the default profile_builder leaves encrypted attributes out; the admin label reads them decrypted -->
  <!-- pin: test/permission_forge/admin/encrypted_people_test.rb#under decrypt: false no reader is asked for a name or email while the model encrypts one the label reads -->
  <!-- pin: test/permission_forge/release_readiness/claims_regression_test.rb#CLAIMS-32 the generated initializer works without a Current class and keeps uuid in the profile -->
- **A LIKE operator on a column that is not text is refused on `operator`, naming the column's type.** `seats
  contains '1'` on an integer column (PostgreSQL), or any LIKE operator on a `json` column, was refused as "is not a
  value Customer.seats can hold" on `field_value`, although the value was fine (field test round 7, D#22). It is now
  "matches text only, and Customer.seats is a column of type integer: use a condition that compares values" on
  `operator` (en, sq, mk; the JSON API's 422 is keyed `operator`), checked on the same occasions as a value; a stored one
  still matches nothing, and the audit lists it as `non_text_pattern_rules` (Medium while people hold the set) instead of
  `unusable_rule_values` (`Operators::ValueTyping.problem`, `RuleProblem` kind `:pattern_on_non_text`). **No opt-out:**
  such a rule never matched anything; a client that reads the 422 reads `operator`, and an alert on the finding's name
  uses the new one.
  <!-- pin: test/permission_forge/models/permission_set_rule_pattern_operator_test.rb#a LIKE operator on a column no pattern matches is refused on operator, naming the column type -->
  <!-- pin: test/permission_forge/api/generated_defaults_api_test.rb#POST create answers 422 on operator, naming the column type, for a LIKE operator on a column it cannot match -->
  <!-- pin: test/permission_forge/operators/postgres_column_types_test.rb#a LIKE operator on an integer, date or boolean column is refused on operator, naming the column type -->
  <!-- pin: test/permission_forge/operators/rule_problem_taxonomy_test.rb#pattern_on_non_text: a row written past the model is named, denies, is listed, compiles to FALSE -->
- **Field and action rows the gem creates are labelled with their name, never with English made up from it.** The
  field generator, the admin's presets, Sync and bulk add, a row created without a label, and an action row added from
  a controller action stored `name.humanize` ("Billing email", "Created at"), which the Albanian and Macedonian admin
  then showed as if an admin had written it (field test round 7, A#127); a field label an admin blanks is stored as the
  name too (it went back to the humanized English). Rows already stored keep their label;
  `PermissionForge::GeneratedText` recognises a label equal to the name, to the humanized name or to "Untitled Field" as
  generated. `release_readiness/inflection_guard_test.rb` scans all of `lib/permission_forge` now. **Opt out:** write a
  label of your own (admin or API), or translate the column (`activerecord.attributes.<model>.<column>`).
  <!-- pin: test/permission_forge/services/resource_field_generator_test.rb#labels a generated row with its column name, never the humanized English -->
  <!-- pin: test/permission_forge/generated_text_test.rb#an action row made from a controller action key is labelled with the key -->
  <!-- pin: test/permission_forge/generated_text_test.rb#a field label an admin blanks is stored as the name -->
  <!-- pin: test/permission_forge/release_readiness/inflection_guard_test.rb#nothing in app/ or lib/permission_forge inflects English -->
- **A Permission Set, a group or a rule created without a name — or renamed to a blank one — is refused, and a rule
  created without a blocked message stores none.** The install migration's English column defaults ("Untitled Permission Set", "Untitled
  Permission Set Group", "Untitled Rule", "You do not have permission to perform this action.") were stored by an API
  create or a create in code that sent none, and then shown in every language, returned by
  `NotAuthorizedError#failure_messages` and recorded as the audit's `record_label` (field test round 7, D#47). The models
  declare no default (`attribute :name, default: nil`, `attribute :failure_message, default: nil`), so the JSON API
  answers 422 on `name`. A name that is empty or only whitespace is refused the same way, in code, through the API and in
  the admin: every named model (Permission Set, group, rule, Resource, field row, action row) takes the one rule of
  `Concerns::RequiresName`, checked on create and on rename; a rule could be saved with name `""` or `"   "` before
  (field test round 8), and a row stored so stays editable and shows as "Untitled …" in the admin; the install migration of a new install gives those columns no default (an upgraded install
  keeps its column defaults: the model's wins; see the migration guide). A rule whose stored message is the install
  default denies with the locale's sentence (`permission_forge.denials.rule_default`), read at denial time — the cached
  permission hash keeps the stored text. **Opt out:** send a name, and write a `failure_message` of your own.
  <!-- pin: test/permission_forge/generated_text_test.rb#a Permission Set, a group or a rule created without a name is refused, in every locale -->
  <!-- pin: test/permission_forge/api/generated_defaults_api_test.rb#POST create without a name answers 422 on name for a Permission Set, a group and a rule -->
  <!-- pin: test/permission_forge/models/requires_name_test.rb#a new record with a blank name is refused, with one message -->
  <!-- pin: test/permission_forge/api/generated_defaults_api_test.rb#a blank name is refused on create and on update for a Permission Set, a group and a rule -->
  <!-- pin: test/permission_forge/generated_text_test.rb#a rule created without a blocked message stores none, and denies with the sentence of the locale -->
  <!-- pin: test/permission_forge/generated_text_test.rb#a stored install default denies with the sentence of the current locale -->
  <!-- pin: test/permission_forge/generated_text_test.rb#the install migration gives no name of a set, group or rule and no blocked message an English default -->
- **The audit log's own words are codes, shown in the page's language.** The reason the expired-assignment cleanup
  records when given none (`expired`, `Audit::ReasonCodes`) read "Arsyeja: expired" on an Albanian page (field test
  round 7, E#70); the event page, the log's rows and a person's audit tab render it from the locale
  (`pf_audit_reason`). An API change nobody names is stored with the actor label `api_client` (was "API client") and
  the settings observer's `boot` is a code too (`Audit::ActorCodes`); `Admin::ActorLabel` names both in the page's
  language (also an "API client" stored before), and so does the "who holds what" export's `granted_by` (a document
  people read; `granted_by_type` and `granted_by_id` stay as stored). The events export and the API return the stored
  values. **Opt out:** set `config.audit_actor_resolver`, so an API change names its client.
  <!-- pin: test/permission_forge/audit/generated_codes_test.rb#the cleaner records the reason code, and the event page, the log and the person tab render it translated -->
  <!-- pin: test/permission_forge/audit/generated_codes_test.rb#an API client nobody names and the boot are stored as codes and named in the locale -->
  <!-- pin: test/permission_forge/admin/audit_log_test.rb#who holds what names an actor stored as a code in the language of the export -->

- **A label the gem generated is shown as no label, and an English page keeps Rails' English.** A field or action row
  labelled with its own name, the name in English ("Created at", what the generator stored through 0.14) or "Untitled
  Field" read on a Macedonian or Albanian page as written — "Created at created_at" on the Fields tab (field test
  round 7, A#127) — and a column with a row and one without carried two names on one grid ("Api token" against
  `api_token`, B#26). `Admin::FieldLabel` and `Admin::ActionLabel` treat a generated label as none
  (`PermissionForge::GeneratedText.label?`) and fall back to the host's translation, then — only while `I18n.locale` is
  English — Rails' own English for the name (`human_attribute_name`: "Created at", what an English host saw before),
  then the name in `<code>`, shown once (the grid no longer reads "api_token api_token"); a label an admin wrote still
  wins. The field drawer, the action form, a set's and a group's name and the rule builder show generated text as a
  blank field with a translated placeholder (`Admin::Prefill.text`), and saving that blank back is no change: the
  stored text stays and no change or audit event is recorded (`Admin::Prefill.posted`, asked by every one of those
  saves; a set's and a group's name field is not `required` while it holds generated text, so a page under an
  install-default name saves any other change; typed text renames, and a blank over a label an admin wrote is stored
  as the name, as before). A blank sent for a description that holds nothing is no change either. A Permission Set,
  group or rule stored under an install-default English name ("Untitled Rule") is named in the page's language
  wherever the admin shows it (`Admin::RecordName`, `pf_record_name`; the locale-leak walk stores those defaults on the
  walked records) — the record lists of a Permission Set's and a person's Audit tab included (under
  `audit_trail_enabled`), whose CSV exports keep the stored values. **Opt out:** write a label or a name of your own, or
  translate the column (`activerecord.attributes.<model>.<column>`).
  <!-- pin: test/permission_forge/admin/generated_text_display_test.rb#a generated field label is no label: Rails English on an English page, the name verbatim elsewhere -->
  <!-- pin: test/permission_forge/html/generated_text_pages_test.rb#a generated label and no row read the same on a muting set, in every language (B#26) -->
  <!-- pin: test/permission_forge/html/generated_text_pages_test.rb#the field drawer pre-fills no generated label, and keeps an admin label -->
  <!-- pin: test/permission_forge/html/generated_text_unchanged_submit_test.rb#an unchanged field drawer keeps a generated label: no change, no event -->
  <!-- pin: test/permission_forge/html/generated_text_unchanged_submit_test.rb#a set under an install-default name: an unchanged submit changes nothing, a change saves -->
  <!-- pin: test/permission_forge/html/generated_text_unchanged_submit_test.rb#a rule under an install-default name and message: an unchanged builder save changes nothing -->
  <!-- pin: test/permission_forge/html/generated_text_pages_test.rb#the Permission Set Audit tab names generated text in the page language; its CSV keeps the stored values -->
  <!-- pin: test/permission_forge/admin/generated_text_display_test.rb#a set, group or rule stored under an install default name is named in the page language -->
  <!-- pin: test/permission_forge/html/locale_leak_test.rb#every screen shows only translated words and host data -->
- **The rule builder's preview says what the save would say.** It runs the save path in memory — the builder's own
  checks, then the model's validations on the attributes the sentence shows — and shows the first refusal
  (`Admin::RulePreview`): an "is between" with one end typed read "a, is not a value status of Customer can hold"
  (field test round 7, B#87), and now reads "⚠ Will not save Enter both ends of the range.", as the save does; a rule
  the save would take shows its sentence. A preview before a value is entered names the missing value instead of
  "…". **No opt-out:** the preview only words what the save already refuses.
  <!-- pin: test/permission_forge/html/rule_preview_property_test.rb#the preview says the first error the save would show, or none when the save goes through -->
  <!-- pin: test/permission_forge/html/rule_preview_property_test.rb#B#87: an "is between" with one end says the range needs both ends -->
- **The rule builder's checkboxes are read as every admin flag is.** `current_user`, `include_nulls` and `is_active`
  were compared with `"1"`, so `"true"` or `"on"` read as false; they go through `ParamShapes.flag` now (`true`, `on`,
  `1`, `t` in any case; an unchecked box keeps its default), and a value that is no boolean goes back with the
  `flash.invalid_param` message, nothing saved. **No opt-out:** the admin's own forms post `1` and `0`, which read as
  before.
  <!-- pin: test/permission_forge/html/rule_form_flags_test.rb#the builder reads "true", "on", "off" as the one boolean reading does -->
  <!-- pin: test/permission_forge/html/rule_form_flags_test.rb#a include_nulls the admin cannot read goes back with the flash, nothing saved -->
- **Dry runs say "would", and answer that they did no cache work.** `rake permission_forge:audit_events:purge` with
  `DRY_RUN=1` printed "Would delete 3 audit event(s)" above "Audit events deleted: 3" (field test round 7, E#55); every
  label of `RakeOutput` that says a change was made has its dry-run form in the same table ("Audit events that would
  be deleted"). The dry runs of `ConsentWithdrawalHandler`, `DataSubjectErasure` and `ExpiredAssignmentCleaner` answer
  `cache: { confirmed: nil, ..., work: false }` (`Cache::Outcome.none`, `Cache::Report#none`; the consent dry run
  answered `confirmed: true`, the other two had no `cache`), and the rake line reads "none — no cache work was done".
  An outcome of real cache work keeps its four keys. **No opt-out:** a script that read a dry run's `cache[:confirmed]`
  reads `work`.
  <!-- pin: test/permission_forge/tasks/dry_run_output_test.rb#every label that says a change was made has its "would" form -->
  <!-- pin: test/permission_forge/tasks/dry_run_output_test.rb#the purge's dry run says would on every line -->
  <!-- pin: test/permission_forge/tasks/dry_run_output_test.rb#the consent withdrawal's dry run did no cache work, and says so -->
  <!-- pin: test/permission_forge/tasks/dry_run_output_test.rb#every dry run answers no cache work -->
### Deprecated

- **An `api_auth` that sets `@admin = true` on the controller to open `GET /api/stats`.** Set
  `config.api_stats_authorization = ->(controller) { … }` instead. While that option is unset, `@admin` still allows,
  warning once per process through `PermissionForge.deprecator`; once it is set, `@admin` is ignored. Removed in 0.16.
  <!-- pin: test/permission_forge/api/dashboard_controller_test.rb#an @admin set by api_auth no longer allows the stats -->
  <!-- pin: test/permission_forge/api/dashboard_controller_test.rb#with api_stats_authorization set, @admin no longer decides -->
- **`PermissionForge::Admin::SensitiveColumns`** — use `PermissionForge::SensitiveColumns`; the old constant answers
  with the new class and warns through `PermissionForge.deprecator`. Removed in 0.16.
  <!-- pin: test/permission_forge/sensitive_columns_test.rb#PermissionForge::Admin::SensitiveColumns is gone: the old name raises NameError -->
- **`pf_time_ago`** (`ApplicationHelper`): it read Rails' `datetime.distance_in_words` keys, English without
  rails-i18n; it now answers as `pf_relative` and warns once through `PermissionForge.deprecator`. Removed in 0.16.
  <!-- pin: test/permission_forge/helpers/application_helper_test.rb#pf_time_ago is gone: no helper defines it and no view of the gem calls it -->

### Removed

- **`PermissionForge::Engine.apply_masked_attributes_to_managed_models`**, deprecated in 0.14: use
  `PermissionForge::MaskedModels.apply(only:)`.
  <!-- pin: test/permission_forge/engine_boot_paths_test.rb#the engine carries no boot, masking or warning logic, and nothing reaches into it -->
- **The removal of 0.13's cache keys.** Through 0.14 every invalidation also removed the bare keys 0.13 wrote
  (`user_<id>`, `tenant_<t>_user_<id>`), so that a rolling deploy from 0.13 reached both versions' entries;
  `Cache::UserKeys::PREVIOUS_ENTRY_NAMESPACES` is now empty and an invalidation removes this version's (`v2:`) entries
  only: a revocation made by a 0.15 process no longer reaches what a 0.13 process has cached, which keeps serving it
  until `cache_ttl`. An application still on 0.13 follows
  [From 0.13](https://github.com/fetijashari/permission_forge/blob/main/docs/migration-guide.md#from-013), which states
  both directions and its two paths (through 0.14, with no such window, or straight to 0.15, accepting it).
  <!-- pin: test/permission_forge/cache/user_keys_test.rb#an invalidation names the stamp, the v3 keys and the v2 keys of 0.15, and no bare key of 0.13 -->
  <!-- pin: test/permission_forge/cache/user_keys_test.rb#the entries live under v3, the v2 entries of 0.15 are the previous namespace -->
  <!-- pin: test/permission_forge/docs/upgrade_notes_test.rb#From 0.13 states the cache gap in both directions and the two paths -->

### Fixed

- **A session flag with a control character is a condition nobody can judge.** `requires_session_flag` with a newline,
  a tab or a NUL byte is refused on save; a stored one makes a muting set apply to every request and a granting set grant
  nothing (`ActivationConditions#session_flag_broken?`), and `rake permission_forge:audit` and Home list it with the other
  broken conditions. <!-- pin: test/permission_forge/models/permission_set_condition_rows_test.rb#a session flag with a control character is refused, and a stored one cannot be judged -->
- **A NUL byte in any text attribute of the permission models is a validation error.** A save from code (the console,
  a host's service) with one raised — PostgreSQL's driver refuses any statement carrying it, the uniqueness checks
  included, and SQLite on Rails 7.1 reads the statement cut short; the admin and the API already dropped NUL bytes from
  request parameters. A value stored before keeps the row's other attributes editable.
  <!-- pin: test/permission_forge/concerns/validates_column_lengths_test.rb#a NUL byte in a string being written is a validation error, before any validator queries with it -->
- **The rule builder's live sentence keeps up with typing**: a newer input aborts the request before it, so a late
  answer no longer overwrites the newer sentence, and a redirect (a lapsed session) or a whole page is never put into
  the panel.
  <!-- pin: test/permission_forge/html/admin_script_hygiene_test.rb#the rule preview aborts a stale request and injects fragments only -->
- **The dependency validation names the prerequisite by its label** ("requires Read to be enabled", in the request's
  language) instead of the column (`read_access`); sq and mk no longer say "Permission Set", "commit and deploy" or
  "fail-open" in English, and the Effective access action pills word their state, not only a glyph.
  <!-- pin: test/permission_forge/models/resource_test.rb#the dependency message names the prerequisite by its label in every locale -->
  <!-- pin: test/permission_forge/i18n_test.rb#the left-behind lint bites -->
  <!-- pin: test/permission_forge/html/state_rendering_test.rb#an action pill on Effective access words its state, not only its glyph -->
- **A toast no longer covers the sidebar's language and theme switch at desktop widths** (1024px): toasts centre over
  the main column (`--pf-sidebar-width`). The browser layout check now also runs at 390 and 1024px.
  <!-- pin: test/permission_forge/html/layout_lint_test.rb#every scroll container in the stylesheet is a containing block, and the frame paints its cue -->
- **"Review and save" titled the browser tab with a raw value** (`{one: "Review %{count} change", …}`) in every locale:
  the page title now counts the changes. Every admin template is now rendered by the whole-UI walks (the reviews,
  previews, Home cards, the audit log off or refused), so their lints cover it.
  <!-- pin: test/permission_forge/html/admin_page_paths_test.rb#every POST answered with a page renders it -->
  <!-- pin: test/permission_forge/html/admin_page_paths_test.rb#every template under app/views is rendered by a walked screen -->
- **A stored rule never raises at read time.** A rule row with an operator this version does not know (`regex`) raised
  `ArgumentError`, one with a join type that is none (`inner`) raised `ConfigurationError` — from `permission_scoped`,
  `find_by`, `find_by!`, and under `auto_query_scoping = :filter_only` from `Customer.count` and every other query —
  a 500 for every holder of the set. Such a rule matches nothing: `permission_scoped` is empty, `find_by` denies with
  `NotAuthorizedError`. A registry injected as a Hash or as an object answering `fetch(name)` is asked the same way.
  <!-- pin: test/permission_forge/services/permission_rule_applier_test.rb#the holder of such rules is denied every record, in every read path, never a 500 -->
- **A rule naming a missing column denies instead of raising.** A rule whose field name is not a column of its table
  (`onwer_id` on `Customer`, written past the model, or a column renamed since) reached the database, so every
  `find_by` / `find_by!` / `permission_scoped` (and every query under `auto_query_scoping`) of each holder of its
  Permission Set raised `ActiveRecord::StatementInvalid` — a 500 in the host app. Under every built-in operator it now
  matches nothing, like a value the column cannot hold: its holders are denied every record of the resource. A custom
  operator's rule is still left to the database.
  An RLS policy compiles such a rule to `FALSE` (the sync failed on it; see `GENERATOR_VERSION` 7 under Changed). A new
  such rule is refused on save (see Changed). See
  [Using the wrong field name](docs/row-level-rules.md#using-the-wrong-field-name).
  <!-- pin: test/permission_forge/services/rule_value_typing_test.rb#a column the table does not have matches nothing, under every built-in operator -->
  <!-- pin: test/permission_forge/services/rule_value_typing_test.rb#a table that is none of the rule's matches nothing; a custom operator is still left to the database -->
  <!-- pin: test/permission_forge/services/rls_operator_sql_test.rb#a column the table does not have compiles to FALSE, whatever the operator or value -->
- **Duplicating a set no longer fails on a row stored before today's checks** (an unknown operator or join type, a
  mask strategy that is not one, an IP entry that is no address): the copy keeps the stored values and behaves like
  its original; whatever a copy still cannot hold is a flash naming the row, never a 500 (admin Duplicate, "Start
  from", group Duplicate, API `clone`).
  <!-- pin: test/permission_forge/services/copy_stored_values_test.rb#admin_duplicate copies a set holding a stored rule_operator and keeps it -->
  <!-- pin: test/permission_forge/services/copy_stored_values_test.rb#a copy the validations still refuse is a flash naming the row, in the admin -->
- **A join type this version does not know is applied by the default scope too** (it matches nothing); skipped there,
  it left `auto_query_scoping` wider than `find_by` and `permission_scoped`. A stored rule whose field name holds a
  control character can be edited (switched off). An IPv4-mapped request address (`::ffff:10.0.0.5`) matches IPv4
  entries. `EditableLock.permits?` answers for a group membership.
  <!-- pin: test/permission_forge/security/rule_join_type_test.rb#a blank join_type is a filter rule to the applier, the default scope and the model alike -->
  <!-- pin: test/permission_forge/models/permission_set_rule_validation_test.rb#a stored field name the format refuses stays editable in its other attributes, refused when it changes -->
  <!-- pin: test/permission_forge/services/permission_set_condition_evaluator_test.rb#an IPv4-mapped IPv6 request address matches the IPv4 entries -->
  <!-- pin: test/permission_forge/admin/editable_lock_test.rb#permits? answers for a group membership: refused both ways while the group is locked -->
- **A rule whose association path cannot be joined denies instead of raising.** A join rule whose
  `field_accessor_path` names no association (`ownr` instead of `owner`, saved through the API with a 201 before this
  release) made every `find_by` / `find_by!` / `permission_scoped` of each holder of its Permission Set raise
  `ActiveRecord::ConfigurationError` ("Can't join 'Customer' to association named 'ownr'") — a 500 in the host app —
  and the audit did not list it. Such a rule — and one through a polymorphic `belongs_to`, a record-dependent scope
  (also one reached along a `:through`, which raised `NoMethodError` when Rails built the join), a broken `:through` /
  `inverse_of` or a class that cannot be loaded — now matches nothing under every operator: the join is never built.
  Paths ActiveRecord joins are unchanged. An RLS policy compiles such a rule to `FALSE` (see Changed).
  <!-- pin: test/permission_forge/models/permission_set_rule_path_test.rb#a holder of a rule whose path cannot be followed is denied every record, never a 500 -->
  <!-- pin: test/permission_forge/security/rule_join_type_test.rb#an association path that cannot be followed matches nothing -->
  <!-- pin: test/permission_forge/operators/rule_path_test.rb#every path ActiveRecord raises for is broken, at the segment it raises for -->
- **A rule value with a NUL byte, or a field name with a control character, matches nothing.** A `field_value`
  carrying a NUL byte (a row written past the model; the request layer drops NUL bytes from parameters) was quoted
  into the statement, which the database read cut short — `ActiveRecord::StatementInvalid` for every holder. It is
  now unusable under every operator, built-in or custom (`Operators::ValueTyping.unquotable?`): the rule matches
  nothing, the audit lists it (`unusable_rule_values`) and Home names it; a new or changed value with a NUL byte is
  refused ("must not contain a NUL byte"; a stored one leaves the row editable). A `field_name` with a control
  character (a newline, a NUL byte) in a segment is no name (`Operators::RuleColumn.name?`): it matches nothing under
  a custom operator too, where a missing column used to reach the database as written.
  <!-- pin: test/permission_forge/services/permission_rule_applier_test.rb#a value with a NUL byte, or a field name with a control character, matches nothing -->
- **The admin no longer draws a rule that matches nothing as a working rule, and shows what it names as stored.** A
  rule naming a missing column read "Only show Customers where Stauts is active, or Stauts is empty" on the Rules tab.
  The Rules tab, the delete confirmation, the field page, the rule preview, a person's effective access (and its
  Records cell, which now summarises such a rule first) and the Permission Set's records summary now say "⊘ Matches
  nothing" and why ("`stauts` is not a column of Customer", "`ownr` is not a relationship of Customer") with the rule
  as stored, never "or empty"; the rule's edit page opens with a banner saying so (a rule written with
  `update_column` is still `valid?` — the checks run when what it names changes — so the page shows what the row
  holds) (en, sq, mk). A missing name is shown as code as stored (it read "Onwer" and "Ownr" like real names); a
  relationship that exists but cannot be followed keeps its label.
  <!-- pin: test/permission_forge/html/broken_rules_admin_test.rb#the Rules tab says the rule matches nothing, and never "or empty" -->
  <!-- pin: test/permission_forge/html/broken_rules_admin_test.rb#the edit page of such a rule says so, as stored -->
  <!-- pin: test/permission_forge/html/field_test_round_five_admin_ui_test.rb#a broken name is shown as stored, in code, wherever the problem is said -->
- **An empty step in a rule's association path no longer breaks the admin.** A path like `parent..owner` (written past
  the model) made Home and the Rules tab raise (`human_attribute_name('')`); it reads "The relationship path has an
  empty step (two dots in a row, or a dot at the start)", and saving one says "has an empty association name".
  <!-- pin: test/permission_forge/html/broken_rules_admin_test.rb#Home says why a relationship cannot be followed, and names an empty step of the path -->
  <!-- pin: test/permission_forge/models/permission_set_rule_path_test.rb#each cause has its own message -->
- **A model file that raises while it loads no longer breaks Home or the Rules tab.** `Operators::RuleProblem` and
  `Operators::RuleColumn.for_rule` rescued only `NameError`, `ArgumentError` and `ActiveRecordError`: a model (or an
  association's class) whose file raised while it loaded made every page that describes rules a 500. A `ScriptError`
  (`SyntaxError`, `LoadError`) there, or any error while the rule's own model loads, is now "cannot tell" for those
  callers (no problem shown, the save not refused); a `StandardError` while an association's class loads makes the
  path broken ("… whose class cannot be loaded": shown, refused on save, matches nothing). The applier never answers
  for a model it cannot load: a `ScriptError` propagates from the query as before.
  <!-- pin: test/permission_forge/models/permission_set_rule_path_test.rb#a model file that raises while it loads is "cannot tell" for the admin, never an answer from the applier -->
- **A field masked with a strategy this app does not know never raises.** `Services::MaskValue.call` raised
  `ArgumentError` for a strategy it did not know — from the model's masked getter, `attributes`, `as_json`,
  `FiltersResponseAttributes`, the admin's Fields tab — for a row written past the model, a blank strategy, or a custom
  strategy removed from `config.custom_mask_strategies` after rows named it. It masks fully (`********`) and reports
  the name once per process.
  <!-- pin: test/permission_forge/services/mask_value_test.rb#call masks fully with a strategy it does not know, blank included, and never raises -->
- **The field drawer no longer rewrites a mask strategy this app does not know to `full`.** Saving another change
  (a label) saved `full`, audited as a strategy change, and the drawer showed "Masked (emial)" with no option
  selected. It now flags the strategy ("Unknown mask strategy — masked fully until fixed") and offers the stored name,
  selected and marked unknown, so a save that changes something else keeps it; only picking a strategy changes it.
  <!-- pin: test/permission_forge/html/broken_rules_admin_test.rb#saving the drawer with another change keeps a strategy this app does not know; picking one changes it -->
  <!-- pin: test/permission_forge/html/broken_rules_admin_test.rb#a field whose mask strategy this app does not know is drawn masked, with a badge, never a 500 -->
- **A Resource named after a constant that is no model** (`Kernel`, `String`, a model without its table) made
  `ResourceFieldGenerator`, `ResourceWithFieldsBuilder` (the admin's "Add resource" preset path) and the API's
  `generate_fields` raise `NoMethodError`. The generator creates no fields and logs one line; the API answers 422.
  <!-- pin: test/permission_forge/services/resource_field_generator_test.rb#returns empty array when resource name is not a valid class -->
- **API: an activation condition is never dropped silently.** `POST`/`PATCH /api/permission_sets` permitted
  `allowed_ips` as a scalar only, so a JSON array was dropped without a word (201 with `allowed_ips: null`, 200
  changing nothing) and an "office only" granting set applied from any IP. `allowed_ips` now takes a String (commas,
  newlines or spaces between entries) or an Array of Strings, normalised by the one parser; hours take an integer (or a
  String of digits); a session flag a String; `null` clears. Any other shape (an object, a boolean, a number for a
  list, an array for a flag or an hour) is a 422 keyed by the attribute, as is a list with no entry (`[]`, `[""]`).
  <!-- pin: test/permission_forge/api/permission_set_conditions_api_test.rb#the recorded scenario: an office-only granting set written as an array grants from the office only -->
  <!-- pin: test/permission_forge/api/permission_set_conditions_api_test.rb#an IP list with no entry is a 422 saying null clears the condition -->
- **A uniqueness race is no longer a 500.** Two requests that create the same assignment, group membership, Resource
  or field at the same moment both pass the uniqueness validation, and the unique index refuses the second INSERT
  (`ActiveRecord::RecordNotUnique`), which nothing rescued. The API now answers it with the validation's own 422,
  keyed by the attribute (`{"user_id": ["already holds this Permission Set"]}`, `{"name": ["already exists in this
  permission set"]}`); the admin goes back to the page the form was on (303, never another host; its home page
  without a Referer) with the same message in an alert. `PermissionForge::UniqueConflict` names the validation from
  the index the adapter's error names and parses nothing else; an index that belongs to no validation of the gem's
  models is a 422 on `base` / a generic alert.
  <!-- pin: test/permission_forge/security/route_fuzz_test.rb#duplicate insert: POST /api/permission_sets/:set/users is the validation 422 -->
  <!-- pin: test/permission_forge/security/route_fuzz_test.rb#duplicate insert: POST /assignments goes back to the form with the message -->
- **A column a migration added while the process was up was invisible**: a rule on it matched nothing at run time
  (`RuleColumn.find`), "Sync fields" and the field generator did not create its row, the Fields tab and the rule
  builder did not offer it and flagged a configured row on it "missing", a new `updated_at` was not made read-only, a
  `_uuid` variant got no entry in the permission hash, a declared virtual field that became a column stayed
  "virtual", the GDPR audit skipped it and the RLS generator left the tenant predicate out. Each reads it now without
  a restart (`SchemaRead`). A removed column leaves the process at its next comparing read (the admin's Resource page,
  Sync fields, the audit). A table a migration created while the process was up is found too (`data_source_exists?`
  caches a negative answer; `SchemaRead.table?` asks again at most every 30 s).
  <!-- pin: test/permission_forge/schema_freshness_test.rb#every reader sees a column a migration added after the schema was read, without a reset -->
  <!-- pin: test/permission_forge/schema_freshness_test.rb#a table created after the schema cache said it is not there is found -->
- **A response key two fields map to reads by the stricter of them.** With custom `field_variant_mappings` that send
  two fields to one name (`supplier_id` and `supplier_ref` both to `supplier_key`) and a model without that name,
  `FiltersResponseAttributes` read a serializer's `supplier_key` by the first field's entry, so a hidden second field
  left the key readable. It now reads by the strictest of the fields' entries: read only if every one reads, edit only
  if every one edits, masked if any masks (with that field's strategy). The default mappings never send two fields to
  one name.
  <!-- pin: test/permission_forge/field_variants_test.rb#a response key two fields map to is hidden when either field is -->
  <!-- pin: test/permission_forge/field_variants_test.rb#a variant two fields map to gets the strictest of their entries -->
- **The admin's effective-access explanation follows the engine on explicit-over-derived variant rows** (`variant_of`
  is nil for an explicit row).
  <!-- pin: test/permission_forge/admin/effective_access_test.rb#an explicit Hidden row for a variant name is hidden, in the engine and here -->
- **A person's effective access composes single-table inheritance the way the engine does.** The view of
  `VipCustomer` showed the subclass entry's own fields and rules, while the engine reads the strictest field entry
  along the chain (`ResourceChain.fields`) and the rules of every entry: a field the base masks read as Editable, and a
  base entry without Read (which hides every field) was not shown at all. A subclass entry now lists the rules of its
  base entries too (a View All on the subclass skips only its own rules), its fields are composed along the chain, the
  resource flags follow `PermissionHashBuilder.granted_flags` (edit and delete only with read, Modify All only with
  View All), the Why panel says which Resource decided ("Decided by Customer, which this inherits from …", "Hidden: it
  inherits from Customer, which doesn't allow Read."), and a field drawer's "In other sets" / "Explain for" reach the
  base Resources a subclass answers to.
  <!-- pin: test/permission_forge/admin/effective_access_test.rb#a subclass entry lists the base entry's rules too, and View All on the subclass skips only its own -->
  <!-- pin: test/permission_forge/admin/effective_access_test.rb#a subclass shows its fields as the chain composes them: the strictest entry decides -->
- **Effective access: the Why panel credits a set only with what it did to the entry.** A Muting Permission Set that
  masks or hides a field no set shows made the panel read "⊘ Hidden by muting" and "Contractors forces this field
  masked." for a field that was hidden because nobody granted it; a muting row that takes editing away was listed for
  a field nobody could edit; with two mutes the weaker one was named first; two masking sets were listed in an
  unstable order, so the first strategy named could differ from the one applied; a mask on a field already masked, or
  a mute on a subclass field its base's grants already hide, was credited too. The badge and the first reason now
  always word the entry's level (and strategy).
  <!-- pin: test/permission_forge/html/admin_view_models_test.rb#every WHY level word equals the level the hash entry gives, for every state -->
- **Effective access says how each Permission Set shows a field.** The WHY panel of a field said "✓ Sales rep shows
  this field." when Sales rep shows it masked. It now reads by level: "shows this field masked (Email)", "shows this
  field read-only", "shows this field and lets people edit it", and for Muting Permission Sets "hides this field" or
  "forces this field masked" (`Admin::EffectiveAccess::FieldSource`, `FieldOutcome#grants` / `#mutes`).
  <!-- pin: test/permission_forge/html/field_test_round_two_copy_test.rb#the WHY panel says how each set shows the field -->
  <!-- pin: test/permission_forge/html/field_test_round_two_copy_test.rb#a muting set that forces a mask says so, in every locale -->
- **A field hidden by a Muting Permission Set reads "⊘ Hidden by muting" everywhere.** The field's row said so, but its
  Why panel and the field drawer's "Explain for" showed "∅ Hidden", the badge of a field no set grants; "Explain for"
  also did not say which base Resource decides an inherited field. Row, panel and "Explain for" now draw the same
  badge (`pf_effective_field_badge`) and the same "Decided by …" sentence.
  <!-- pin: test/permission_forge/html/field_test_round_four_admin_ui_test.rb#the Why panel of a field hidden by muting reads as its row does -->
  <!-- pin: test/permission_forge/html/labels_and_attention_admin_test.rb#Explain for names the base Resource that decides an inherited field, as the Why panel does -->
- **"Across all Permission Sets" on an action drew two glyphs** ("✎ ✓ Permitted", "⊘ ⊘ Blocked"); it now reads as
  the action's "Right now" badge.
  <!-- pin: test/permission_forge/html/state_rendering_test.rb#action permitted: Right now and Across all sets word it alike -->
- **The Conditions tab dropped the "same start and end hour" error**: the form refused the window but showed no
  message. The error is drawn under the hour selects, which are marked invalid and point to it.
  <!-- pin: test/permission_forge/html/labels_and_attention_admin_test.rb#the same start and end hour is said next to the hour selects, which are marked invalid -->
- **A record footer that reads "Unknown" says it once, and why.** A change written with no actor (a runner, a job)
  read "Last edited by Unknown" with nothing more, a record created and edited that way read "Created by Unknown · … ·
  Last edited by Unknown", and an explanation started with "Unknown:" again. The footer names Unknown once ("… · Last
  edited today"), adds that no actor was named for the change and that `PermissionForge.with_audit_actor` names one —
  the event page's explanation, from the same helper.
  <!-- pin: test/permission_forge/html/field_test_round_five_admin_ui_test.rb#the footer and the event page explain Unknown with one helper and the same words -->
  <!-- pin: test/permission_forge/html/field_test_round_two_copy_test.rb#a change made by code with no audit actor names it as the audit log does, with a hint -->
  <!-- pin: test/permission_forge/html/labels_and_attention_admin_test.rb#a record created and edited with no known actor reads Unknown once in its footer -->
- **The audit event page explains an unknown actor.** An event with no actor read "Unknown · Unknown" with an "All
  events by this actor" link. It now names Unknown once, gives the same explanation as the record footer without
  repeating "Unknown:" in front of it, and the link reads "All events with no known actor".
  <!-- pin: test/permission_forge/html/field_test_round_three_admin_test.rb#the event page of a change with no actor explains Unknown and links to every such event -->
  <!-- pin: test/permission_forge/html/field_test_round_four_admin_ui_test.rb#the event page names Unknown once: the explanation does not start with it again -->
- **"Created by" names who the audit log names.** A record created by the HTTP Basic admin (or an API client) has
  no `created_by_id` — the column holds a user id — so the footer said "Created by System" and a Permission Set's
  Assignments tab "by System", next to "Last edited by admin (password prompt)" and an audit log that named
  "admin (password prompt)". Footers, the Assignments tab, "Assigned by" (person pages, Home), the audit tabs of the
  Person and Permission Set pages and their CSV now take the creator from the record's creation event
  (`permission_set.created`, `assignment.granted`, ...) when the audit log has one, and fall back to `created_by`
  otherwise. The `created_by_id` / `updated_by_id` columns are unchanged.
  <!-- pin: test/permission_forge/html/creator_label_test.rb#a set and an assignment made by the HTTP Basic admin: footer, grid and audit tab name who the audit log names -->
  <!-- pin: test/permission_forge/html/creator_label_test.rb#a person stamped in created_by, with no event, is still named from the column -->
- **Views decided "locked" from the record alone** (13 sites) and so offered what the server refused: Remove and bulk
  revoke on a locked Muting Permission Set's holders, Delete on a set in a locked group, adding or removing members of a
  locked group, the rule links on a locked field's drawer; the Locked badge on a row now follows the chain (a resource or
  rule of a locked set is locked).
  <!-- pin: test/permission_forge/html/locked_pages_test.rb#a locked Muting Permission Set: holders may be added and kept longer, not removed or ended sooner -->
- **A locked Permission Set only offers the end dates it accepts.** The "Change end date…" menu of a locked granting set
  offered "30 days from today" and "No expiry", which the lock then refused; it now lists only the presets that narrow
  access (the other way round for a Muting Permission Set; `Admin::EditableLock.expiry_choices`). A person's Assign
  drawer lists a locked set that cannot take holders as disabled with a "Locked" badge and a note, instead of leaving it
  out. Home's "Ending soon" card shows the "Locked" badge in place of "Extend 30 days" where extending would be
  refused (a locked granting set), and keeps offering it for a locked Muting Permission Set, where extending narrows.
  <!-- pin: test/permission_forge/admin/editable_lock_test.rb#expiry_choices offers only what the lock lets through, in the set's direction -->
  <!-- pin: test/permission_forge/html/admin_behaviour_test.rb#the Assign drawer lists a locked granting set as locked, not hidden, and cannot assign it -->
  <!-- pin: test/permission_forge/html/admin_behaviour_test.rb#Home offers "Extend 30 days" only where the lock lets it through, and says Locked where not -->
- **Home's privacy audit no longer offers "Fix" for a field of a locked Permission Set.** The field drawer refuses
  every change to a locked set's (or Resource's, or field's) fields, including a mask, so "Fix" opened a drawer with
  nothing to do and "This is intended" was offered when only the set was locked. Such a finding now shows the Locked
  badge and a "View field" link (`AttentionItems::SensitiveFinding#locked?`, by `Admin::EditableLock`), and the
  drawer of a locked field says "Locked, so nothing here can be saved." instead of "Saving applies to … immediately."
  The note under the card's title says to choose "This is intended" only while a listed finding has the button
  (`AttentionItems::SensitiveFinding#acknowledgeable?`).
  <!-- pin: test/permission_forge/html/field_test_round_three_admin_test.rb#the privacy audit shows a field of a locked set as Locked, with no Fix and no This is intended -->
  <!-- pin: test/permission_forge/html/field_test_round_three_admin_test.rb#the drawer of a locked field does not say what saving would do -->
  <!-- pin: test/permission_forge/html/field_test_round_four_admin_ui_test.rb#a privacy audit whose rows are all locked does not tell the admin to choose This is intended -->
- **A locked rule that matches nothing says how it gets fixed.** On Home its row has the Locked badge (as on the
  privacy card) and says the set is managed by the system or API that created it, so the rule is fixed there (or the
  set unlocked in code): its page only offers a copy, which would leave the rule as it is.
  <!-- pin: test/permission_forge/html/field_test_round_five_admin_ui_test.rb#Home shows the Locked badge on a locked rule and says where it gets fixed -->
- **Read-only inputs look read-only.** A locked record's inputs (the field drawer's Label and Description, the
  conditions' IP list) were white boxes like editable ones; they are now filled and do not light up on hover (still
  focusable and announced read-only), and a locked set's name and description no longer show an edit outline.
  <!-- pin: test/permission_forge/html/field_test_round_five_admin_ui_test.rb#read-only inputs are drawn filled, without the hover of an editable one -->
  <!-- pin: test/permission_forge/html/field_test_round_five_admin_ui_test.rb#a locked field drawer keeps Label and Description read-only, labelled -->
- **Re-saving a filter rule that carried a relationship path turned it into a join rule.** The builder loaded the
  stored path of a filter rule (`join_type` nil) and saved it back as `joins`, which changed what the rule matched. It
  loads a path for join rules only (`PermissionSetRule#join_rule?`, the one definition), so a filter rule stays one.
  <!-- pin: test/support/decision_parity/rules.rb#a filter rule that carries a path stays a filter rule through the builder -->
- **Fixing a misspelled relationship keeps the rule's field.** A join rule whose stored path names no relationship
  (`ownr`) showed the first relationship as if it were chosen next to "This model or relationship no longer exists";
  its select now shows "Pick a relationship…" (marked invalid) and the field select keeps the stored field
  (`email_address (as stored)`), so picking the relationship again keeps it when it is a column there — Save answered
  "Pick the field to check." and the field was lost.
  <!-- pin: test/permission_forge/html/field_test_round_five_admin_ui_test.rb#a relationship that is not there shows "Pick a relationship…", not the first one as if chosen -->
  <!-- pin: test/permission_forge/html/field_test_round_five_admin_ui_test.rb#picking the relationship again keeps the stored field when it is a column there -->
- **A save the rule builder refuses names the field as the builder does.** The model's errors were shown as Rails'
  full messages ("Field accessor path names ownr, …", in English in every locale); they now carry the builder's own
  label ("Relationship names ownr, …", "Field to check names `onwer_id`, which is not a column of …", in the page's
  language). The API's field-keyed messages are unchanged.
  <!-- pin: test/permission_forge/html/field_test_round_five_admin_ui_test.rb#a refused save names the field as the builder does, in every locale -->
- **Rule builder: the banner of a rule that matches nothing names the right fix.** It said "Pick the field again" for
  an unknown condition, join type or a value the column cannot hold; it now says what to change for each kind of
  problem (`RuleProblem#remedy`), and no longer repeats the stored name ("`stauts` is not a column of Customer ·
  stauts").
  <!-- pin: test/permission_forge/html/rule_builder_explanations_test.rb#the banner says the stored name once -->
- **Home's "unenforced rules" and "rules that match nothing" worked on two different sets of resources** (one added
  `read_access`); both read `Resource.in_effect` now. A `join_type` of blanks counted as a join rule in SQL and as a
  filter rule in Ruby; Home and the boot warning count by `filter_join_type?`. A `requires_session_flag` /
  `allowed_ips` of newlines counted as a condition to the SQL scopes and not to `conditional?`; the scopes strip them
  too.
  <!-- pin: test/support/decision_parity/rules.rb#join_type_rules agrees with filter_join_type? on whitespace, for Home and the boot warning -->
- **One definition per decision, read where it was re-derived.** `ManagedIndex.cache_key` reads the tenant through
  `PermissionForge.ambient_tenant_id`; `FieldVariants` composes a shared variant through `ResourceChain.strictest`;
  the cloner copies rows in the hash builder's order (`PermissionHashBuilder.sort_rows`).
  <!-- pin: test/permission_forge/release_readiness/one_definition_guard_test.rb#one definition: the ambient tenant (PermissionForge.ambient_tenant_id / .ambient_tenant) -->
- **The People page marked every permanent assignment "due for review" while `admin_stale_assignment_days` was nil**
  (`nil.to_i` days); it now uses the same threshold as Home and the audit (the 90-day default).
  <!-- pin: test/support/decision_parity/rules.rb#stale: the People page, Home, the audit and the auditor agree with the setting nil and set -->
- **The Fields tab's bulk "Add" wrote rows the presets and Sync never would.** Bulk "Editable" on new columns gave
  `created_at` / `updated_at` edit access (the presets and Sync give Rails' timestamps read-only), and bulk "Read-only"
  on `email` gave it unmasked under `gdpr_defaults` (the presets start it Masked), Editable on a Resource without Edit
  gave `email` Masked, and any posted name (`id`, `xyz`) got a row. The three paths now build the row in one place.
  <!-- pin: test/support/decision_parity/fields.rb#(a) Customer, muting=false, gdpr_defaults=true, edit: presets, bulk and the generator write the same rows -->
- **Under Rails 7.2+ `permanent_connection_checkout = :disallowed` a schema read raised** (saving a Permission Set with
  tenancy on, a rule's column, the timestamps): reads go through the connection pool. An unreadable schema now leaves
  generated timestamps Read-only, not Editable.
  <!-- pin: test/permission_forge/schema_read_connection_test.rb#a Permission Set saves with tenancy on, and the tenant readers answer, where the deprecated reader raises -->
  <!-- pin: test/permission_forge/schema_read_connection_test.rb#a timestamp row stays Read-only when the columns cannot be read (fail closed) -->
- **A column added after `MaskedAttributes` arrived was read raw through its getter** (`[]` and `as_json` hid it); it
  is guarded once Rails defines the attribute methods again.
  <!-- pin: test/permission_forge/concerns/masked_late_columns_test.rb#a column added after the concern arrived is guarded by its getter, as by [] and as_json -->
- **"This is intended" did not reach `rake permission_forge:audit_masks` (exit 1) or the boot warning**, which also
  said "GDPR pattern" for a `filter_parameters` match; all four surfaces share one predicate now.
  <!-- pin: test/support/decision_parity/fields.rb#(b) a row marked "This is intended" is reported by no surface, and by every surface without the mark -->
  <!-- pin: test/support/decision_parity/fields.rb#(b) the boot warning names what matched: the GDPR pattern, or the host filter_parameters -->
- **The GDPR audit reported a Hidden row as "readable unmasked".** `rake permission_forge:audit_masks`, the
  `unmasked_personal_data` finding and `cross_set_unmasking` took every row with `mask_access: false`, so a Hidden
  row (read off) of `email` was listed as personal data in the clear and as overriding another set's mask. Only a row
  that exposes the field (read on, no mask) is reported now.
  <!-- pin: test/support/decision_parity/fields.rb#(g) the GDPR audit names exactly the rows that expose a field in the clear; a Hidden row never -->
- **`config.ignored_fields` given as Symbols were ignored by the field generator** (the admin honoured them): the
  generator created rows for `uuid`, `id`, …
  <!-- pin: test/support/decision_parity/fields.rb#(a) Symbol ignored_fields keep their columns out on every path -->
- **A blank virtual field name made "Add resource", Sync and the Fields tab fail** (`ActiveRecord::RecordInvalid`, a
  500) for a host whose `extra_fields_method` lists one; the generator already skipped it. Every path skips it.
  <!-- pin: test/permission_forge/services/blank_name_rows_test.rb#the admin paths skip a blank virtual field name like the generator does -->
- **Copying a Permission Set that holds a field or action row with a blank name failed whole** (such a row, written
  before the names were checked, cannot be created again). The copy leaves those rows out, copies the rest and logs
  how many it skipped.
  <!-- pin: test/permission_forge/services/blank_name_rows_test.rb#cloning a set with blank-named field and action rows skips those rows and copies the rest -->
- **`GdprFieldAuditor`'s `view_all_on_pii_resource` finding listed switched-off field rows** among the resource's
  personal-data fields.
  <!-- pin: test/permission_forge/services/gdpr_field_auditor_view_all_test.rb#a switched-off field row is not among the personal-data fields of a bypassing resource -->
- **A field row created without a label is labelled with its name.** A `ResourceField` created through the
  API or a console without a label took the install migration's column default, "Untitled Field", and the admin
  (Home's privacy audit, the Fields tab) showed that instead of the field; generated rows already had a label from
  their name. A new row whose label is blank or "Untitled Field" now gets its name as its label (`billing_email`) on
  create; a label set later is kept, and existing rows are not changed (rename them in the admin). Resource actions
  have no label default (a blank one reads as the action key).
  <!-- pin: test/permission_forge/models/resource_field_test.rb#a new row without a label is labelled with its name -->
  <!-- pin: test/permission_forge/models/resource_field_test.rb#the label default applies on create only -->
- **The console shows the gem's own configuration names.** With `filter_parameters_integration` the GDPR pattern
  `\Aname\z` (meant for people's names) reached the gem's models through `ActiveRecord::Base.filter_attributes`, so
  `#inspect` printed `name: [FILTERED]` for a Permission Set, a Permission Set Group, a Resource, a field, an action
  and a rule. Each of these models now sets its own `filter_attributes`: the application's filters, unable to match
  `name`, `label` or `field_name` (configuration), still hiding whatever else they matched (a rule's `field_value`, a
  description). `AuditEvent` hides `actor_label` and `record_label`, which name people, whenever the application's
  filters hide a `name`. Request-parameter logging, SQL bind logging and the host's models are unchanged.
  <!-- pin: test/permission_forge/inspection_filters_test.rb#a gem model's inspect shows its name under the GDPR patterns; another attribute stays filtered -->
  <!-- pin: test/permission_forge/inspection_filters_test.rb#AuditEvent hides the labels that name people when the application's filters hide a name -->
- **Auto-applied masking reaches the development server.** With Rails 8's development `:memory_store` (or 7.1/7.2's
  `:null_store`) and `auto_apply_masked_attributes = :auto`, a `Resource` row created from a runner, a console or a
  rake task never reached the running server, which served the model's columns in clear while `masked_field?` said
  `true`, until a restart. In development, with a store that cannot carry the masking token, each request or job now
  re-reads the `Resource` names (one query at most every 2 seconds) and masks the model at the next request. No other
  environment runs that query; there the boot warns that a model first named in another process stays unmasked until a
  restart, with the remedies (a shared store, `include PermissionForge::Concerns::MaskedAttributes` with
  `auto_apply_masked_attributes = false`, or a list of models). See [Cache
  Consistency](docs/configuration.md#cache-consistency).
  <!-- pin: test/permission_forge/masking_sync_test.rb#development with a per-process store masks a model named from another process at the next request -->
  <!-- pin: test/permission_forge/masking_sync_test.rb#development re-reads the Resource names at most every DATABASE_RECHECK seconds -->
  <!-- pin: test/permission_forge/cache_warnings_test.rb#production with a per-process or a null store warns that masking is not announced -->
- **The masking-token warning says why, and a store that keeps nothing is not asked.** A store that keeps nothing
  (`cache_backend = :null`, a `:null_store`, Rails 7.1/7.2's development default) logged "The cache store did not
  give or keep the masking token" at boot with no cause or remedy; such a store is no longer asked for the token (the
  boot warning above explains what it means). For a store that fails, the warning now names what the store did — its
  error, or "(it did not answer, or a read right after a write came back empty: the store is down, full, or evicts the
  key at once)" — before the consequence and the remedy (a shared store that keeps entries, or `MaskedAttributes`
  included in the models).
  <!-- pin: test/permission_forge/masking_sync_test.rb#a store that keeps nothing is asked for no token and logs no token warning -->
  <!-- pin: test/permission_forge/release_readiness/masking_sync_regression_test.rb#PERF-N1b a store that does not answer is asked once per pause and logged once -->
- **A gem that loads `rails/generators` at boot no longer hides the audit-table check.** The boot took any process
  with `Rails::Generators` loaded for a generator run and skipped the missing-table warning. It now looks for the
  command `bin/rails generate` / `destroy` loads (`Rails::Command::GenerateCommand` / `DestroyCommand`).
  <!-- pin: test/permission_forge/audit/boot_warnings_test.rb#Rails::Generators alone is no generator run -->
  <!-- pin: test/permission_forge/audit/boot_warnings_test.rb#a generator is running while bin/rails generate or destroy boots the app -->
- **The admin's Erase and Home Clean-up said the web processes kept the cached permissions — while running in the web
  process.** Both recorded `process_local: true` and the log read "in its own process only: the web and job processes
  kept theirs" although the serving process had cleared its store (the person lost access at once). The outcome now
  records where it ran (`in_request`), and the sentence and the flash name the *other* web workers and the job
  processes.
  <!-- pin: test/permission_forge/audit/cache_scope_events_test.rb#cleanup.expired_assignments from an admin request says process-local for the other processes only -->
- **`ConsentWithdrawalHandler` from a runner on a per-process store answered `invalidated: true` and recorded no
  scope.** `consent.withdrawn` carries the outcome like the other three events, the result carries `cache`, and the
  admin's Withdraw consent flash says when the store is per-process.
  <!-- pin: test/permission_forge/audit/cache_scope_events_test.rb#consent.withdrawn on the suite's memory store says process-local in the event and the result, in every locale -->
- **`ExpiredAssignmentCleaner` and `BulkPermissionSetAssignment` from the admin and the API ignored the cache store's
  answer in the flash and said nothing about scope.** The Home Clean-up flash and the bulk assign/revoke flashes say
  when the store did not confirm (`maintenance.cleaned_cache_kept`, `bulk_assignments.assigned_cache_kept` /
  `revoked_cache_kept`) and when it is per-process.
  <!-- pin: test/permission_forge/html/refresh_cache_failure_test.rb#a refresh the store confirmed is announced as done -->
- **`permissions.invalidated` says which processes it reached.** The runtime event (the `cache` group) now carries
  `process_local` and `in_request` (the scope every summary event's `Cache::Outcome` carries), so with a per-process
  store its audit sentence ends with the same cache-scope suffix instead of reading as if every process dropped the
  user's permissions; with `confirmed: false` it says the store did not confirm the removal, never that it was
  cleared.
  <!-- pin: test/permission_forge/audit/runtime_plumbing_test.rb#a rebuilt and an invalidated permission hash are published, stored only with the cache group -->
- **Users made by Rails 8's `bin/rails generate authentication` show and are found by their email.** That generator
  names the column `email_address`, and PermissionForge only read `email`: a person without a name column showed as
  "User #2" in the admin, searching people by email found nobody, "Paste emails or names" in bulk assignment reported
  existing people as not found, and the cached profile (`permissions_hash[:profile][:email]`) was empty. The admin
  labels, people search and bulk matching now read `email`, then `email_address` (bulk matching tries every such
  column the table has), and the default `profile_builder` and the one the install generator writes fill the
  profile's `email` key from `email_address` when `email` is missing or blank. An existing generated initializer keeps
  its `profile_builder`: change its `email:` to `user.try(:email).presence || user.try(:email_address)` to get the
  same. Users with an `email` column see no change.
  <!-- pin: test/permission_forge/admin/email_address_people_test.rb#the label shows the email_address when there is no name -->
  <!-- pin: test/permission_forge/admin/email_address_people_test.rb#people search finds an email_address in SQL -->
  <!-- pin: test/permission_forge/admin/email_address_people_test.rb#the default profile_builder fills email from email_address and still prefers email -->
- **An `expires_at` that is not ISO 8601 is refused.** The API (`POST …/users`, `POST …/users/bulk`) and the admin's
  Undo after a removal read `expires_at` with `Time.zone.parse`, which takes any text with a recognisable fragment:
  `"tuesday"` or `"next tuesday-ish"` became today 00:00 and was answered 201 with an assignment that had already ended,
  and `"2030-02-30"` became 2 March. `expires_at` is now read only as an ISO 8601 date (`2026-10-22`, now the end of
  that day in `Time.zone`: see **Changed**) or date and time (`2026-10-22T10:00`, optional seconds and fraction, `T` or one
  space, optional `Z` or `±HH:MM`); anything else is a 422 in the API (a 400 in the admin) and assigns nobody. The
  formats are listed in [`docs/admin-api.md`](docs/admin-api.md#expires_at-formats). The values the admin itself sends
  are unchanged.
  <!-- pin: test/permission_forge/api/permission_set_users_controller_test.rb#an expires_at that is not ISO 8601 is a 422 and assigns nobody, single and bulk -->
  <!-- pin: test/permission_forge/api/permission_set_users_controller_test.rb#every accepted expires_at form is stored as the time it names, single and bulk -->
  <!-- pin: test/permission_forge/security/bad_input_test.rb#restore with an unreadable end date is a 400, not a permanent assignment -->
- **An API `permission_set_group_id` that starts with digits no longer names another group.** The integer column cast
  `"12ab…"` (a uuid that starts with digits) to 12, so `PATCH …/permission_sets/:uuid` could move the set into the
  group whose id is 12. Only a string of digits is read as an id now; anything else is a uuid (under `:uuid`) or a 422.
  <!-- pin: test/permission_forge/api/record_identifier_test.rb#a uuid that starts with digits is never read as a group id -->
- **The 401 of a refused `api_auth` was always in the default locale** (the request's locale was assigned by a later
  callback); it now follows `locale` / `Accept-Language` like every other API error.
  <!-- pin: test/permission_forge/api/envelope_schema_test.rb#GET /api/permission_sets (permission_sets#index) answers the schema in its success and in every error class -->
- **`GET …/permission_sets/new`, `…/:identifier/edit`** (and the same under resources, fields, actions, rules and
  groups) raised `AbstractController::ActionNotFound` — Rails' own 404 page, outside the API envelope: the API routes
  no longer draw `new` / `edit`, so `…/new` reads as an identifier (the JSON 404 "Record not found") and `…/edit`
  reaches the catch-all (the JSON 404 "No API endpoint answers this path and method").
  <!-- pin: test/permission_forge/api/envelope_schema_test.rb#…/new and …/:identifier/edit answer the JSON 404 envelope -->
- **The audit called `current_user` on a `uuid` column a value the column cannot hold** (it judged the id as `0`); it
  now judges it as a number and as a uuid, and lists it only when neither fits.
  <!-- pin: test/permission_forge/operators/postgres_column_types_test.rb#current_user on a uuid column is a uuid only when the user id is one -->
- **RLS: the policy's "no activation condition" quoted a newline, a carriage return and a tab through `squish`**,
  which turned them into spaces; the `view_all` EXISTS is built without it.
  <!-- pin: test/rls/rls_rule_parity_test.rb#a set whose condition texts are blanks is unconditional to the policy, as to the app layer -->
- **`rake permission_forge:stale_assignments` refuses a `THRESHOLD_DAYS` it cannot read.** The value was read with
  `to_i`, so `THRESHOLD_DAYS=`, `abc`, `0` or `-3` became a threshold of 0 (or less) days and reported every permanent
  assignment, exiting 1. Anything that is not a whole number of days from 1 to 36500 now prints what is expected on
  stderr and exits 2, without running the report.
  <!-- pin: test/permission_forge/tasks/audit_rake_tasks_test.rb#stale_assignments refuses a THRESHOLD_DAYS that is not a number of days -->
- **`rake permission_forge:audit` says why `FAIL_ON` fails the build**: `Failing: N finding(s) at or above <level>
  (FAIL_ON=<value>).` on stderr before the exit 1 (FORMAT=json output on stdout stays parseable).
  <!-- pin: test/permission_forge/tasks/rake_output_test.rb#FAIL_ON says why it fails the build -->
  <!-- pin: test/permission_forge/tasks/rake_output_test.rb#FORMAT=json keeps stdout parseable when FAIL_ON fails -->
- **The `no_rules` finding's advice follows `auto_query_scoping`.** It said "enable auto_query_scoping" also when it
  was on (under `config.preset = :strict`).
  <!-- pin: test/permission_forge/services/security_audit_test.rb#no_rules advises enabling auto_query_scoping only while it is off -->
- **Lists in the admin read in Albanian and Macedonian.** A list of people, sets or resources ("Bob Sales and Carol
  Support" on the set page, the review, the assign drawer, the confirmations, the "Assigned" notice) was joined by
  `Array#to_sentence`, which reads Rails' `support.array` keys: an app without `rails-i18n` has them in English only.
  The admin now joins every list with the connectors of the gem's own keys (`permission_forge.support.array.*`, in
  en, sq and mk; helper `pf_to_sentence`, `Admin::ListSentence`); a test fails on a bare `to_sentence` in `app/` or
  `lib/`.
  <!-- pin: test/permission_forge/html/field_test_round_five_admin_ui_test.rb#a list reads with the connectors of each locale -->
  <!-- pin: test/permission_forge/html/field_test_round_five_admin_ui_test.rb#nothing in app/ or lib/ joins a list with a bare to_sentence -->
- **In Albanian and Macedonian the admin showed English where it had no key of its own**: Rails-core validation
  messages ("can't be blank", "has already been taken", or "Translation missing: sq.errors.messages.blank"),
  humanized column, model, association and action names in the effective-access tab, the Home privacy card, the Field
  lookup, the rule builder's selects and sentences, the sync panel and the "New Resource" list, the audit log's record
  names ("Permission Set #1" from `titleize`), the person and Permission Set audit CSV headers, the Settings page's
  configuration values. Each now comes from a `permission_forge.*` key or is the stored name verbatim.
  <!-- pin: test/permission_forge/html/locale_leak_test.rb#every screen shows only translated words and host data -->
- **Locale file fixes.** The sq locale file mixed „…“ and “…” (three keys); `ui.badges.fail_open` was "Fail-open" in sq
  and mk; the Settings intro said "deploy" in both.
  <!-- pin: test/permission_forge/i18n_test.rb#sq quotes with one pair of quotation marks -->
- **`pf_operator_label`, the audit log's actor type / category / source / filter labels and the condition flag
  labels showed an unknown value humanized** ("made up operator"); they show it as stored.
  <!-- pin: test/permission_forge/helpers/application_helper_test.rb#pf_operator_label shows an unknown operator as stored, never humanized -->
- **Admin wording.** The empty Rules tab says "every Customer record they can read" (it said "every Customers"); the
  banner of a Muting Permission Set's resource says "take access away from everyone who has “No PII exports”" (it
  said "No PII exports's people"). A person shown by the email or the "User #2" fallback is named in full in sentences
  ("What User #2 can do right now"; it said "What User can do"), and an email label takes its initials from the local
  part (`dave@acme.test` is "DA"; it was "DT"). In a Muting Permission Set the drawer of a field without a setting
  says the set takes nothing away from it, instead of "Blocked by default" and a link to
  `unconfigured_field_strategy`, which only decides for granting sets.
  <!-- pin: test/permission_forge/html/admin_copy_test.rb#the empty Rules tab names the resource in the singular, in every locale -->
  <!-- pin: test/permission_forge/html/admin_copy_test.rb#the muting banner quotes the set name instead of a possessive -->
  <!-- pin: test/permission_forge/html/admin_copy_test.rb#a person labelled by the fallback is named in full on the person page -->
  <!-- pin: test/permission_forge/admin/services_test.rb#an email label takes its initials from the local part -->
  <!-- pin: test/permission_forge/html/admin_copy_test.rb#the field drawer of a Muting Permission Set explains the unconfigured field the same way -->
- **Adding a resource to a Muting Permission Set says what it takes away.** With "Leave everything unchanged" the toast
  read "Added Customer with 0 fields" and the page warned "⚠ Sync fields with model · 8 new columns not configured",
  although a column with no setting in a Muting Permission Set takes nothing away. The toast now says "Added Customer.
  It mutes nothing yet: choose below what it takes away." (or what the preset took away: "It takes away Create, Edit,
  and Delete."), and the sync panel is shown as information ("8 columns with no setting, so they mute nothing"). It
  still warns when a configured field's column is gone, and for granting sets as before
  (`Admin::FieldRows#sync_warning?`).
  <!-- pin: test/permission_forge/html/field_test_round_two_copy_test.rb#a muting resource added with nothing changed says it mutes nothing yet, and the sync panel is no warning -->
  <!-- pin: test/permission_forge/html/field_test_round_two_copy_test.rb#a muting resource added with a preset that takes something away says what it takes away -->
- **The savebar of a Permission Set only shows up on its other tabs once there is something to save.** The
  Assignments tab said "Assigning or revoking applies immediately" above "No unsaved changes · Review and save". On
  every tab but Resources the bar is hidden while nothing joined to it (the set's name, description, group, Active)
  has changed; without JavaScript it stays, as the way to save those.
  <!-- pin: test/permission_forge/html/field_test_round_two_copy_test.rb#the set savebar is quiet on the tabs that apply at once, and stays rendered for the header -->
  <!-- pin: test/permission_forge/html/field_test_round_two_copy_test.rb#only a page running the script hides a quiet savebar, and only while nothing changed -->
- **"Review and save" says what it did not apply.** A request that turns on Edit (or Delete, View All, Modify All)
  while Read is off — a form the admin never sends — was answered "No changes to save." It now says "Customer: Edit not
  turned on, because Read is off" (Modify All: "because it needs View All and Edit"), in the alert when nothing else
  changed and on the review page next to the changes that do apply (`Admin::ChangeSet#refused`).
  <!-- pin: test/permission_forge/html/admin_behaviour_test.rb#a crafted Edit-without-Read says Edit was not turned on because Read is off -->
  <!-- pin: test/permission_forge/html/admin_behaviour_test.rb#the review lists a refused flag next to the changes that do apply -->
  <!-- pin: test/permission_forge/admin/change_set_test.rb#Modify All without View All and Edit is refused as needing them -->
- **A success toast no longer covers the "unsaved changes" bar.** On a page with that sticky bar the toasts are shown
  at the top of the window instead of the bottom.
  <!-- pin: test/permission_forge/html/admin_behaviour_test.rb#toasts move to the top of a page that has a savebar -->
- **Effective access shows the whole rule in the Records cell**, wrapped, instead of cutting it mid-word ("Owner is
  the cur").
  <!-- pin: test/permission_forge/html/admin_behaviour_test.rb#the Records cell shows the whole rule, wrapped, not cut with an ellipsis -->
- **Every Permission Set page scrolled the whole document sideways on a phone** (to 619px at 360–600px) and the
  Permission Set index to 410px, with no cue: a screen-reader-only header cell of the wide grid is `position:
  absolute` and the scroll frame was not its containing block, so the cell sat at its static position in the page,
  outside the frame's clipping, and widened the document. `.pf-scroll-x` and every scroll container are `position:
  relative` now, so what they clip scrolls with them.
  <!-- pin: test/permission_forge/html/layout_lint_test.rb#every scroll container in the stylesheet is a containing block, and the frame paints its cue -->
- **Placeholders that were sentences clipped at phone width**: the Home search in every locale, the people pickers in
  Macedonian, the Permission Set description in Macedonian (53 characters). They are short now (a value or
  placeholder wider than its input ends in an ellipsis), with the sentence as a hint under the control where one is
  needed.
  <!-- pin: test/permission_forge/html/layout_lint_test.rb#every placeholder fits a phone-width box in every locale -->
  <!-- pin: test/permission_forge/html/field_test_round_five_admin_ui_test.rb#the Permission Set description placeholder fits a phone-width input in every locale -->
- **On a phone, long content ran past the card's edge**: a setting's long option list or pattern, the how-to snippet
  panel, a person's long email, a long model name and the group's people picker were cut off; they wrap, or scroll
  inside their own box.
- **The Assignments grid's column headers line up with their cells.** Each row was its own grid, so the
  content-sized actions column took a different width in the header (empty) than in the rows, and "Until 14 Nov"
  sat under "Assigned". The Assignments and Permission Sets tables now share one grid between head and rows
  (CSS subgrid). When the card is narrower than the table (a phone), each Assignments row stacks instead of scrolling
  sideways, where "Reason" was cut off.
  <!-- pin: test/permission_forge/html/field_test_round_three_admin_test.rb#a table with a content-sized column shares one grid between its head and rows (subgrid) -->
  <!-- pin: test/permission_forge/html/field_test_round_four_admin_ui_test.rb#a narrow card stacks each Assignments row instead of scrolling it -->
- **The Fields grid's level controls line up across rows.** A masked row's strategy preview ("Email · j***@acme.com")
  was a cell of its own that pushed its level control left, and at 600px wrapped "Details ›" onto its own line. The
  preview now sits under the level control, no wider than it.
  <!-- pin: test/permission_forge/html/field_test_round_three_admin_test.rb#the mask preview sits under the level control, inside its column -->
  <!-- pin: test/permission_forge/html/field_test_round_three_admin_test.rb#the preview does not widen the level column -->

- **JSON `null`, or a blank form value, for a NOT NULL column was a 500.** `"is_active": null`, `"label": null`,
  `"mask_strategy": null`, a rule's `"name": null` or `"include_nulls": null` on any API create or update — and a
  blank Active flag on the admin's group form (a boolean column casts `""` to nil) — raised
  `ActiveRecord::NotNullViolation`. The eight permission models now refuse nil for every column the schema declares
  NOT NULL (`ValidatesRequiredColumns`, read from the schema, so a new column is covered; the primary key, the
  timestamps and `uuid` are filled on create, a column with a presence rule of its own or of a required `belongs_to`
  keeps that message): a 422 keyed by the attribute in the API, the form again with the message in the admin (a blank
  flag is no boolean: "must be true or false"). A NOT NULL violation no validation foresaw is the 422 envelope (`base`)
  in the API and a flash in the admin.
  <!-- pin: test/permission_forge/security/not_null_input_test.rb#API: JSON null or a blank form value on a NOT NULL column is a 422 keyed by the attribute, on create and update -->
  <!-- pin: test/permission_forge/security/not_null_input_test.rb#admin: a blank Active flag on the group form goes back to the group with the message -->
  <!-- pin: test/permission_forge/security/not_null_input_test.rb#API: an unforeseen NotNullViolation is a 422 envelope -->
  <!-- pin: test/permission_forge/concerns/validates_required_columns_test.rb#every permission model refuses nil in each of its NOT NULL columns -->
- **A Hash or a list in the audit tab's `days`, `who`, `type` or `views` was a 500** (a Permission Set's audit tab, its
  CSV, and a person's audit tab). They are read as typed text, `days` as one of the offered counts.
  <!-- pin: test/permission_forge/security/bad_input_test.rb#the audit tab reads a Hash or a list in days, who, type or views as no filter -->
- **A negative or huge `rule[remove_step]` in the rule builder was a 500** (`path.first(-1)`); it is read as a count
  of steps between 0 and the path's length, else no removal.
  <!-- pin: test/permission_forge/security/bad_input_test.rb#the rule builder reads a negative or huge remove_step as no removal -->
- **The person list read `page=2abc` as page 2.** A page is read by `ParamShapes.integer` there too: anything that is
  not a whole number is the first page.
  <!-- pin: test/permission_forge/release_readiness/integer_param_guard_test.rb#a page that is not a whole number is the first page of people -->
- **An audit sentence said "cleared" when the cache store said no.** `cache.cleared` with `cache_confirmed: false` and
  `permissions.invalidated` with `confirmed: false` read "cleared the cached permissions", and on a per-process store
  the suffix added "cleared in its own process only". They now say the store did not confirm the clear, and the suffix
  for an unconfirmed operation says only that the store lives in each process (`audit_log.cache_scope.unconfirmed`,
  en/sq/mk).
  <!-- pin: test/permission_forge/audit/cache_sentence_truth_test.rb#a clear of every cache the store did not confirm is not told as cleared -->
  <!-- pin: test/permission_forge/audit/cache_sentence_truth_test.rb#an invalidation the store did not confirm is not told as cleared -->
  <!-- pin: test/permission_forge/audit/cache_sentence_truth_test.rb#the scope suffix of an unconfirmed operation on a per-process store does not say cleared either -->
- **An invalidation inside a host's web request said the web processes kept their cached permissions — from a web
  process.** `in_request` was true only for the admin and the API; it is now true for any code of a web server
  process (`Cache::Report.in_request?`, the one definition, with `Warnings.server_process?`), and the suffix for a
  process of its own no longer names the web processes ("…cleared only in the process that ran it (an in-memory
  store): every other process kept theirs.").
  <!-- pin: test/permission_forge/audit/cache_sentence_truth_test.rb#an invalidation inside a host controller request of a server process records in_request -->
  <!-- pin: test/permission_forge/audit/cache_sentence_truth_test.rb#the own-process suffix never names the web processes -->
- **`OPTIONS` and `TRACE` under the API, and a form or multipart body Rack cannot parse, answered Rails' own pages.**
  The verbs reached no route (`RoutingError`); a body such as `a[=1&%%%` raised `ActionController::BadRequest` while
  Rails read the parameters for its instrumentation, before `rescue_from`, giving Rails' 400 in `text/html`. The verbs
  now get the JSON 404 envelope, the bodies the 400 envelope an unreadable JSON body gets.
  <!-- pin: test/permission_forge/api/unmatched_routes_test.rb#OPTIONS and TRACE under the API answer the JSON 404 envelope -->
  <!-- pin: test/permission_forge/api/envelope_schema_test.rb#~answers the schema in its success and in every error class -->

- **Every admin form works in an API-only application.** `rails new --api` also leaves out `Rack::MethodOverride`, so
  with the three middlewares docs/admin-ui.md names, every edit and delete form (a POST with a hidden `_method`) answered
  404 "No route matches [POST] …" (field test round 7, D#67). The engine brings its own,
  `PermissionForge::AdminMethodOverride`, in the engine's middleware stack: it runs for the admin's paths only (a
  full-stack host's own is a no-op before it) and skips the JSON API's. A full-stack host's own `Rack::MethodOverride`
  runs before the router for every path, the API's included, as Rails has it: there a POST with `_method` or
  `X-HTTP-Method-Override` reaches the API as that verb, and `api_auth`, the forgery posture and the authorization
  lambdas still decide it (docs/admin-api.md "Method override"). An API-only host has none, so its API sees the verb
  that was sent.
  <!-- pin: test/permission_forge/engine_method_override_test.rb#an admin form posted with _method=delete reaches the destroy route -->
  <!-- pin: test/permission_forge/engine_method_override_test.rb#the JSON API is left alone: _method and the override header do not change its verb -->
  <!-- pin: test/permission_forge/engine_method_override_test.rb#in a full-stack host the host's Rack::MethodOverride applies to the JSON API too, behind api_auth -->
  <!-- pin: test/permission_forge/docs/doc_samples_test.rb#an API-only host: the JSON API works, the admin names the middlewares it needs -->
- **The admin reads a person's encrypted name or email decrypted.** With `encrypts :email` (or `:name`) on the user
  model, people labels showed the ciphertext JSON, the people search's LIKE matched it (`iv` found everyone) and bulk
  assignment compared it with the pasted text (nobody). Labels read such a column through its attribute type; the
  search and bulk matching leave it out, and match a deterministically encrypted one against the whole value exactly.
  A value this application cannot decrypt (another key) is no label, also under `support_unencrypted_data`, where
  Rails answers it with the stored ciphertext; a value stored in plaintext there reads as written. The default
  `profile_builder` leaves such an attribute out (Changed).
  <!-- pin: test/permission_forge/encrypted_attributes_test.rb#decrypt is nil for ciphertext under another key, whether support_unencrypted_data is on or off -->
  <!-- pin: test/permission_forge/encrypted_attributes_test.rb#decrypt reads a value stored in plaintext under support_unencrypted_data, and nil without it -->
  <!-- pin: test/permission_forge/admin/encrypted_people_test.rb#a label reads the name and email decrypted, never the ciphertext -->
  <!-- pin: test/permission_forge/admin/encrypted_people_test.rb#the search never matches the ciphertext -->
  <!-- pin: test/permission_forge/admin/encrypted_people_test.rb#bulk matching finds a deterministically encrypted email exactly, and nobody by an encrypted name -->
- **A missing name or value is said once.** A Permission Set or a group created without a name answered
  `{"name": ["can't be blank", "can't be blank"]}` (a rule without a value too, on `field_value`): the presence rule
  holds a condition, and the NOT NULL check (`ValidatesRequiredColumns`) did not see it. The NOT NULL check now runs
  after every other validation and adds nothing to an attribute that already has an error, whatever the order the
  validations were declared in (a canary watches the `validate` chain's `:after` callbacks).
  <!-- pin: test/permission_forge/concerns/validates_required_columns_test.rb#a column that already has an error gets no second one, whatever the order of the validators -->
  <!-- pin: test/permission_forge/api/generated_defaults_api_test.rb#POST create without a name or a value names each once -->

- **The Conditions tab explains a condition with the definition that judges it.** A window from 9 to 9 read "☾
  Overnight: active from 09:00 until 09:00 the next morning" under its own error, and the tab's summary sent the reader
  "to the Conditions tab" they were on (field test round 7, E#32): the tab asks `ActivationConditions::HoursWindow`
  (`set?`, `wraps?`, `broken?`), and its summary has an on-tab form. An IP list with an entry that is no address read
  "Only works from office-network." (B#48a): the summary says the list cannot be judged, and one banner lists every
  problem `ActivationConditions#condition_problems` names, with the effect Home's card names (a granting set grants
  nothing, a muting set applies to every request; one key for both, `ui.conditions.effect`). The form refuses what
  the model refuses for the same reason (`HoursWindow#problem`, an hour outside 0–23 included;
  `ActivationConditions.ip_range`).
  <!-- pin: test/permission_forge/html/conditions_explanations_test.rb#a window from an hour to the same hour is never shown as overnight, nor sent to the tab it is on -->
  <!-- pin: test/permission_forge/html/conditions_explanations_test.rb#a granting set's list with an entry that is no address shows one banner with Home's effect -->
  <!-- pin: test/permission_forge/html/conditions_explanations_test.rb#the form refuses an hour outside the day for the reason the model has -->
  <!-- pin: test/permission_forge/release_readiness/one_definition_guard_test.rb#one definition: an hour window: set, overnight, broken (ActivationConditions::HoursWindow) -->
- **A stored rule on a secret column says so where Home's "Fix rule" leads.** The builder opened with no banner and a
  preview that read as fine (field test round 7, B#48b). `Admin::RuleNotes.for(rule)` is the one list of what is said
  beside a stored rule — why it matches nothing (`RuleProblem`), then a secret column (refused for a new rule; this one
  still applies) — drawn by the builder's banner, the preview and a badge on the Rules tab's row. The builder no
  longer offers a column declared with `encrypts`, beside the secret ones, except the one a stored rule names.
  <!-- pin: test/permission_forge/html/rule_notes_test.rb#Home's Fix rule opens a builder that says the rule compares a secret column -->
  <!-- pin: test/permission_forge/html/rule_notes_test.rb#the preview of that rule says it too, and the Rules tab badges the row -->
  <!-- pin: test/permission_forge/html/rule_notes_test.rb#the builder offers no encrypted column, but keeps the one a stored rule names -->
- **A rule's sentence reads its operators from the definitions that decide.** "The current user" is said only where
  the user's id is substituted (one value compared, `ValueTyping.current_user?`), not in a list, where the word is
  compared as written; a range's ends are split as `ValueTyping.split` splits them; "or empty" follows
  `Operators::Registry::NULL_INCLUDING`, the list the RLS policy reads too. `SentencesHelper` keeps no operator list of
  its own.
  <!-- pin: test/permission_forge/helpers/rule_sentence_operators_test.rb#"the current user" is said only where one value is compared -->
  <!-- pin: test/permission_forge/helpers/rule_sentence_operators_test.rb#the operators that add the NULL rows are the strategies that do, and the policy reads the same list -->
- **A Permission Set with two Resources of one single-table-inheritance chain is named with the Resource.** The field
  drawer's "Across all Permission Sets" showed "Sales rep ∅ Hidden" and "Sales rep ◉ Read-only" side by side, and a
  person's effective access "from Sales rep" (field test round 7, B#35); such a row reads "Sales rep · VipCustomer",
  the model marked as host data (`Admin::ChainEntries`, `pf_set_entry_name`). A Muting Permission Set's reasons there —
  a flag, a field or an action it takes away — name the Resource whose row does the muting the same way
  (`pf_muting_set_name`).
  <!-- pin: test/permission_forge/html/sti_set_entries_test.rb#the drawer's rows name the Resource when the set holds more than one of the chain -->
  <!-- pin: test/permission_forge/html/sti_set_entries_test.rb#a person's effective access names the Resource the same way -->
  <!-- pin: test/permission_forge/html/sti_set_entries_test.rb#a person's effective access names the muting Resource the same way -->
- **Home counts people with one Macedonian noun.** "1 лице го има овој сет" stood beside "1 корисник" (field test round
  7, C#92); every count of people on Home uses the noun of `ui.people_count`, in every locale (a glossary test).
  <!-- pin: test/permission_forge/locale_glossary_test.rb#mk: Home counts people with the noun of ui.people_count -->
- **A save that changed nothing says "No changes to save." on every admin form.** The action form said "Saved
  “Export”. It applies immediately.", the rule builder "Saved the rule “Own customers”.", the group page "Group saved.
  No one's access changed.", the Conditions tab "Activation conditions saved.", an applied batch "Saved 0 changes", and
  an end date set to the one the assignment had restated it — none of them changed a row or wrote an audit event (field
  test round 8, B#70). "The save changed something" has one definition, `RecordsAuditEvents#saved_audited_changes?`
  (saved changes minus the bookkeeping columns), which also decides whether the change event is written, with its twin
  before the save, `#audited_changes_pending?`: the admin saves a record only when it holds such a change
  (`SaveNotice#pf_save_changed`), so an unchanged submit no longer invalidates every holder's cached permissions (Rails
  runs the commit callbacks of a save that wrote nothing). The flash goes through `SaveNotice#pf_save_flash`, with no
  cache note; an apply whose every requested change was refused says why, as the review step does. The group keeps its
  sentence for a change that affects nobody. The key moved from `flash.permission_sets.no_changes` to
  `flash.no_changes`.
  <!-- pin: test/permission_forge/html/unchanged_save_flash_test.rb#every admin form that saves a record, submitted unchanged, says No changes to save, writes no event, keeps the cache -->
  <!-- pin: test/permission_forge/html/unchanged_save_flash_test.rb#every walked form submitted with a change says what it saved, writes one event, invalidates the holder -->
  <!-- pin: test/permission_forge/html/unchanged_save_flash_test.rb#an apply whose every change was refused says why, as the review does -->
  <!-- pin: test/permission_forge/html/unchanged_save_flash_test.rb#no admin controller decides by itself whether a save changes something -->
  <!-- pin: test/permission_forge/html/unchanged_save_flash_test.rb#every template with a PATCH form is classified: walked as a save, or why it is not one -->
  <!-- pin: test/permission_forge/release_readiness/one_definition_guard_test.rb#one definition: a save changed something (RecordsAuditEvents#saved_audited_changes?, #audited_changes_pending?) -->
- **The rule builder names a relationship path in the page's language.** Under the relationship picker it printed
  `field_accessor_path: ownr` — the column's name — in every locale, while the banner and the picker's label said
  "Relationship" in the page's language (field test round 8, B#95); it reads "Relationship path: `ownr`" (en, sq, mk).
  A walk of every admin screen, error state and posted page now refuses a column name of the gem's tables followed by a
  colon anywhere but the Technical details panels and the initializer snippets.
  <!-- pin: test/permission_forge/html/raw_attribute_names_test.rb#the rule builder names the stored relationship path in the page language -->
  <!-- pin: test/permission_forge/html/raw_attribute_names_test.rb#no screen prints a column name of the gem as a label -->
- **A person's Effective access row names the Resource a Muting Permission Set acts through.** On a single-table-
  inheritance subclass, Email (muted on Customer) and Phone (muted on VipCustomer) both read "Hidden by No PII exports"
  beside "from Sales rep · VipCustomer", while the Why panel said "No PII exports · Customer" / "· VipCustomer" (field
  test round 8, B#38): the row named the set by itself, and the Why panel found the Resource by walking the set's rows
  again (a guess that missed a field variant and a row whose mute the resource's Read made moot). Each
  `EffectiveAccess::FieldSource` now carries the Resource whose row it credits (`resource_name`: the deciding entry's
  for a grant, the muting row's for a mute) and each blocked flag or action the Resource whose row blocks it
  (`Outcome#muted_on`, the row nearest the model first); the row, the Why panel and "Explain for" name every set
  through `pf_field_source_set_name` / `pf_muting_set_name`. The row and "Explain for" also word the level the
  deciding mutes give and name the same sets (`FieldOutcome#deciding_mutes`: the strongest mute, when its level is the
  level shown, and every set at it): "Masked by MaskA" / "Ana sees it masked: MaskA masks it.", where the row said
  "Hidden by" next to a Masked badge and "Explain for" said "MaskA and NoEditB hides or masks it" (counted now: "HideA
  and HideB hide it", per-level keys in en, sq and mk). A mute that only takes editing away decides nothing when a
  grant shows the field masked (the Why panel still lists it), and is not credited at all when the Resource gives no
  Edit: the field reads "from Sales rep", shown as Read-only because Edit isn't allowed.
  <!-- pin: test/permission_forge/html/sti_field_reasons_test.rb#the row names the Resource whose row mutes the field, as the Why panel and the grants beside it do -->
  <!-- pin: test/permission_forge/html/sti_field_reasons_test.rb#a muting reason words the level the mute decides, not always Hidden -->
  <!-- pin: test/permission_forge/html/sti_field_reasons_test.rb#Explain for words the deciding mute's level and names the sets the row names -->
  <!-- pin: test/permission_forge/html/sti_field_reasons_test.rb#two sets that hide a field are counted in Explain for -->
  <!-- pin: test/permission_forge/html/sti_field_reasons_test.rb#a mute that only takes editing away from a masked field does not decide it: the mask does -->
  <!-- pin: test/permission_forge/html/sti_field_reasons_test.rb#an edit mute on a resource that gives no Edit changes nothing and is not credited -->
  <!-- pin: test/permission_forge/admin/effective_access_test.rb#each source names the Resource whose row it credits; a set with two rows, the one nearest the model -->
  <!-- pin: test/permission_forge/release_readiness/one_definition_guard_test.rb#one definition: the Resource a set acts through on a person's effective access (FieldSource#resource_name, Outcome#muted_on) -->
- **A field hidden by the entry it inherits says so on every surface.** Bob's VipCustomer › Notes row read "∅ Hidden ·
  No set shows it" and "Explain for" said "No set shows this field to Bob.", beside "Sales rep · VipCustomer ◉
  Read-only", while the Why panel said Customer decides (field test round 8, B#39). What decides is the granting
  Customer entry, which hides Notes — not No PII exports, whose mute on Customer.notes changes nothing the granting
  sets showed, so it still never reads "Hidden by muting". `EffectiveAccess::FieldOutcome#reason` is the one decision
  (`:muted`, `:unconfigured`, `:granted`, `:implicit`, `:unreadable`, `:inherited`, `:none`) the row, its colour, the
  Why panel and "Explain for" all word: an inherited hidden field reads "Hidden on Customer, which this inherits from."
  on all three (Explain for draws no other sentence then), and an entry without Read says why on the row too, where it
  read "No set shows it".
  <!-- pin: test/permission_forge/html/sti_field_reasons_test.rb#a field hidden on the base reads the same on the row, the Why panel and Explain for, in every locale -->
  <!-- pin: test/permission_forge/html/sti_field_reasons_test.rb#every field of the subclass reads the same reason on the row, the Why panel and Explain for, in every locale -->
  <!-- pin: test/permission_forge/html/sti_field_reasons_test.rb#the hidden-on reason follows the decision: muting the subclass row too still leaves the base deciding -->
  <!-- pin: test/permission_forge/html/sti_field_reasons_test.rb#a subclass entry without Read says so on the row, as the Why panel does -->
  <!-- pin: test/permission_forge/html/sti_field_reasons_test.rb#Explain for draws no empty sentence when the inherited entry decides -->
  <!-- pin: test/permission_forge/release_readiness/one_definition_guard_test.rb#one definition: why a person's field is at its level (EffectiveAccess::FieldOutcome#reason) -->
- **A muting row on a single-table-inheritance base mutes the variants of the subclass entries it reaches.** This
  widens protection: a muting set whose base Resource hid `price_cents` left the subclass entry's `price` (a reader
  only the subclass defines, a configured field variant) readable and editable in the permission hash, so the derived
  value of a hidden column stayed readable through the subclass, while the admin showed it hidden (field test round 8,
  review P1). `PermissionHashBuilder` took the variants from the muting row's Resource; it now takes each reached
  entry's own (`FieldVariants` of the entry's model), the variants the granting phase wrote. The hash format is
  unchanged.
  <!-- pin: test/permission_forge/services/permission_hash_builder_muting_test.rb#a base row mutes the variants of each entry it reaches, a reader only the subclass has included -->
  <!-- pin: test/permission_forge/admin/effective_access_test.rb#a base row hides a variant only the subclass has, in the engine and here -->
- **An app with no database configured boots.** A fresh `rails new --skip-kamal` app comments its production database
  paths out (the deploy supplies `DATABASE_URL`), and `RAILS_ENV=production SECRET_KEY_BASE_DUMMY=1 bin/rails
  assets:precompile` (the Dockerfile's build step) or any production runner aborted once the gem was installed: the
  boot ping rescued Active Record's errors only, and the sqlite3 adapter refuses a configuration without a file with an
  `ArgumentError` (field test round 8, E#7). `PermissionForge::DatabaseReach` is the one definition of "this process
  cannot use its database" (Active Record's errors and an adapter's `ArgumentError` for its configuration, rescued
  only around Rails' own connection code, a ping or `table_exists?`). The boot ping, auto-applied masking, the audit
  table checks and the audit's `audit_trail` check ask it; the audit table check of `Audit.record` keeps its narrower
  list (`UNREACHABLE_ERRORS`: a database that does not answer or does not exist), so a configuration error there still
  rolls the change back under `audit_change_failure_strategy :raise`. The boot skips its database checks with one line
  naming the cause (`The database could not be reached at boot, or the gem's models could not be loaded
  (ArgumentError: No database file specified. ...)`), and a request
  or job of a process that has not synced reads neither the Resource rows nor the masking token until the Resource
  table can be read: a production runner of such an app — Solid Cache, its production cache store, has no database
  either — logs no SECURITY warning ("masking could not be synced", "The cache store did not give or keep the masking
  token"). A missing table is not remembered either: Active Record's schema cache kept the "no" of a process that
  booted before the Resource table existed, which then never masked until a restart; `DatabaseReach.table_exists?`
  drops a "no" from the cache, so such a process syncs at its first request or job after the migration. A model whose
  table check raises is named in its unmaskable warning with the error. A process that runs
  nothing but asset tasks (`assets:precompile`, `assets:clean`, `assets:clobber`: `BootChecks.asset_build?`) runs the
  configuration warnings only and never connects. (An adapter whose driver gem is missing still fails as Active Record
  loads, as it does without the gem.)
  <!-- pin: test/permission_forge/install/production_boot_without_database_test.rb#assets:precompile boots in production with no database file configured, and never connects -->
  <!-- pin: test/permission_forge/install/production_boot_without_database_test.rb#a production runner with no database file configured boots, says the checks were skipped, and runs -->
  <!-- pin: test/permission_forge/engine_boot_paths_test.rb#DatabaseReach.problem counts an adapter that refuses its configuration as no database -->
  <!-- pin: test/permission_forge/engine_boot_paths_test.rb#MaskedModels.apply answers false, without raising, when the database is not configured -->
  <!-- pin: test/permission_forge/engine_boot_paths_test.rb#a process that has not synced and cannot use its database does not read the masking token -->
  <!-- pin: test/permission_forge/engine_boot_paths_test.rb#a model whose table check raises is named with the error in the unmaskable warning -->
  <!-- pin: test/permission_forge/engine_boot_paths_test.rb#a configuration error of the audit table check rolls the change back; a database gone is unchecked -->
  <!-- pin: test/permission_forge/masking_sync_test.rb#a process that found no Resource table syncs at its next run once the table is there -->
  <!-- pin: test/permission_forge/engine_boot_paths_test.rb#asset_build? is true only when every task Rake was asked for is an asset task -->
- **A production boot no longer calls a `:memory_store` "the Rails development default".** The masking warning of a
  production boot with `config.cache_store = :memory_store` said so (field test round 8, E#66); the clause is now
  added in a development boot only (`CacheWarnings::DEVELOPMENT_DEFAULT`).
  <!-- pin: test/permission_forge/cache_warnings_test.rb#a :memory_store is called the development default in a development boot only -->
- **The JSON API says which authorization lambda it lacks before the first 403.** With `api_enabled` and `api_auth`
  set but `api_action_authorization`, `api_assignment_authorization` or `api_stats_authorization` unset, the API refused
  every change, assignment or stats read (each 403 names the option) and nothing said so earlier (field test round 8,
  D#7; round 7 #12). The server's boot now logs one note naming each missing lambda and what the API refuses without
  it (`api_authorization_unset`, audience `:server`), `rake permission_forge:audit` lists them as the info finding
  `api_authorization_unset`, both read from `PermissionForge::ApiAuthorizations`, and the generated initializer shows
  `api_stats_authorization` beside the other two. The stats item says that an `api_auth` setting the deprecated
  `@admin = true` still passes until 0.16 (the note cannot see it).
  <!-- pin: test/permission_forge/security/api_require_authorization_default_test.rb#the boot names each authorization lambda the API needs and does not have, and what it refuses -->
  <!-- pin: test/permission_forge/services/security_audit_test.rb#an API with api_auth whose authorization lambdas are unset gets an info note naming each and what it guards -->
  <!-- pin: test/permission_forge/security/api_require_authorization_default_test.rb#the install initializer shows all three authorization lambdas -->
- **A blank label is "no label" on every write path: `null`, `""` and white space store the row's name.** Through the
  JSON API a field row's `label: null` was a 422 `{"label": ["can't be blank"]}` while `label: ""` answered 200 and
  stored the empty label, and an action row stored either as sent; the admin stored a blanked field label as the name
  and a blanked action label as `""` (field test round 8, D#25). One model concern, `Concerns::NormalizesLabel`, now
  stores a blank label — and on a new row the install's `'Untitled Field'` column default — as the row's name, on create
  and on update, in code, through the API (200 / 201) and in the admin alike; a Resource's blank label is stored as
  `nil`. A rename relabels a row whose label the gem would generate (the old name or its humanized form:
  `GeneratedText.label?`) instead of leaving
  the old name to read as a label an admin wrote. Checked on create, when the label changes and on a rename only: a
  row stored with a blank label keeps it through a save of its other attributes, whose audit event names no label
  change. **No opt-out:** a label was never meant to be empty; write a label of
  your own to show something else.
  <!-- pin: test/permission_forge/models/normalizes_label_test.rb#a blank field or action label is stored as the name, on create and on update -->
  <!-- pin: test/permission_forge/models/normalizes_label_test.rb#a blank Resource label is stored as nil -->
  <!-- pin: test/permission_forge/models/normalizes_label_test.rb#a save of other attributes leaves a stored blank label, and its event says nothing of a label -->
  <!-- pin: test/permission_forge/models/normalizes_label_test.rb#a rename relabels a row whose label was generated, and keeps one someone wrote -->
  <!-- pin: test/permission_forge/api/blank_label_api_test.rb#a blank label is stored as the name on PATCH, for a field row and an action row alike -->
  <!-- pin: test/permission_forge/api/blank_label_api_test.rb#a blank label is stored as the name on POST, for a field row and an action row alike -->
  <!-- pin: test/permission_forge/html/editing_flows_test.rb#an action label an admin blanks is stored as the name, on create and on edit -->
- **Rails 8.2: an alias of an attribute the query did not load raises `ActiveModel::MissingAttributeError`, as plain
  Rails does.** Rails 8.2 reads an alias with `_read_attribute!`, and its `_read_attribute` no longer takes the block
  that raised for an attribute not loaded (`select(:id)`), so the alias reader `MaskedAttributes` defines returned `nil`
  there. It uses `_read_attribute!` where Rails has it, and the block form on 7.1–8.1 (the Rails-internals canary checks
  both).
  <!-- pin: test/permission_forge/concerns/masked_attribute_aliases_test.rb#that parent and its other subclasses answer as if the concern were nowhere -->
### Documentation

- [Migration guide](docs/migration-guide.md#upgrading-to-015): "Upgrading to 0.15" — run `rake
  permission_forge:audit` first, the behaviour changes with their opt-outs, the locale keys that moved, the removed
  deprecations, and the RLS re-sync (`GENERATOR_VERSION` 7).
  <!-- pin: docs/migration-guide.md#upgrading-to-015 -->
- Every `run` and `file=` block of README.md and docs/*.md executes in a generated Rails 8.1 app (`bin/rails generate
  authentication` + a scaffold `Customer` as generated, PermissionForge installed by the README's own install lines)
  on every test run, one console per document where nobody holds a set yet, with `# => literal` comments asserted;
  the denial flows of "Handling Denials" (a
  Turbo sign-in with no Permission Set, Reload, Sign out, the public index with and without `resume_session`, the
  sign-in page under the guard, README step 4 after an admin-made set, seeds under `:strict`) are driven as requests,
  and in Chrome with Turbo in the `browser` CI job (`test/browser/docs_flows.spec.js`).
  <!-- pin: test/permission_forge/docs/doc_samples_test.rb#every run and file= block of the documentation executes in the docs app, and every literal # => claim holds -->
- [Handling denials](docs/row-level-rules.md#rescuing-them-yourself): the denial handler lives in one place, the
  complete `app/controllers/application_controller.rb` of a Rails 8 authentication-generator app;
  `docs/controller-actions.md` points to it. It renders `errors/forbidden` in the app's layout (with Sign out) and
  sends to sign in only a visitor with no session — never to the refused page (`redirect_back` looped on a refused
  root; a Turbo sign-in ending on a bare 403 reloaded into an empty form). `resume_session` ahead of the guard is
  required on a guarded public action; the `SessionsController` sample is the generator's file plus one `new` line.
  All of it is `file=` blocks the docs app applies.
  <!-- pin: test/permission_forge/docs/doc_blocks_test.rb#the five handler versions the rounds went through are refused -->
  <!-- pin: docs/row-level-rules.md#rescuing-them-yourself -->
- `permission_scoped` / `find_by` apply the row-level rules only: the resource's CRUD flags are the guard's (REST
  actions → flags) or your own `can_read?` check; documented with a driven scenario (a set with a rule and no read:
  rows answered, the page refused).
  <!-- pin: test/permission_forge/docs/doc_samples_test.rb#every run and file= block of the documentation executes in the docs app, and every literal # => claim holds -->
- README Installation and the getting-started guide mount the admin UI and set its credentials; without them there
  is no admin to open. The README Quick Start defines the `user` it assigns, says to run step 4's lines in order (a
  failing `create!` first), and step 5 looks up the person step 4 assigned instead of `User.first`.
  <!-- pin: README.md#installation -->
- The initializer template, README and guides no longer call `controller.current_user` / `controller.current_admin` in
  the authorization examples, which Rails 8's generator does not define (a 500 on the default base controllers):
  they use `PermissionForge.current_user`, and the `audit_actor_resolver` examples show a Rails 8 and a Devise variant
  for HTTP Basic auth.
  <!-- pin: README.md#1-tell-it-who-is-signed-in -->
- [Admin UI](docs/admin-ui.md#rails-8-authentication-generator): with Rails 8's generator as `base_controller_class`, a
  signed-out visit was a 500 (`new_session_path` does not resolve inside the engine); a complete admin base controller
  that redirects through `main_app` and checks for an admin. "API-only applications" sections in the admin UI and
  admin API guides.
  <!-- pin: docs/admin-ui.md#rails-8-authentication-generator -->
- [Controller actions](docs/controller-actions.md#callback-order): the user must be resolved before the guard and any
  model read; an action opened with `allow_unauthenticated_access` needs `prepend_before_action :resume_session`.
  <!-- pin: docs/controller-actions.md#callback-order -->
- [Configuration](docs/configuration.md#how-people-are-labelled-and-searched): how people are labelled, which columns
  are searched in SQL, and that an Array-returning `user_list_resolver` is searched in Ruby and loads every user.
  <!-- pin: docs/configuration.md#how-people-are-labelled-and-searched -->
- [Configuration](docs/configuration.md#where-warnings-appear), Where warnings appear: the one channel policy of
  every boot and configuration warning.
  <!-- pin: docs/configuration.md#where-warnings-appear -->
- [Admin API](docs/admin-api.md#response-format): a flat JSON body is accepted where Rails wraps parameters (only an
  empty, missing or non-object section answers 422); the collection sample shows `meta.pagination`; the condition
  shapes and their 422; the `RecordNotUnique` 422.
  <!-- pin: docs/admin-api.md#response-format -->
- [Admin API](docs/admin-api.md#who-the-audit-log-names-for-an-api-change): why API changes read "API client" even
  from a signed-in browser (the default `api_base_controller_class` runs none of your sign-in, so `Current.user` is not
  set), and the two ways to name the caller: an `api_base_controller_class` that resumes the session, or an
  `audit_actor_resolver` that maps the credential `api_auth` verified (never a caller-chosen header).
  <!-- pin: docs/admin-api.md#who-the-audit-log-names-for-an-api-change -->
- [Admin API](docs/admin-api.md#permission-set-group-users-group-membership--grants-nothing): the group-member
  endpoints say that membership is organisational and grants none of the group's sets.
  <!-- pin: docs/admin-api.md#permission-set-group-users-group-membership--grants-nothing -->
- [Admin API](docs/admin-api.md#disabling-the-api-entirely): while `api_enabled` is off the empty 404 (not the JSON
  envelope) is deliberate: it does not reveal that the API exists.
  <!-- pin: docs/admin-api.md#disabling-the-api-entirely -->
- [Assignment expiration](docs/assignment-expiration.md#rake-task-stale-assignments): `rake
  permission_forge:stale_assignments`, its `THRESHOLD_DAYS`, its output and its exit status 1 when it finds stale
  assignments.
  <!-- pin: docs/assignment-expiration.md#rake-task-stale-assignments -->
- [Getting started](docs/getting-started.md#wiring-a-scaffold): `as_json` leaves out a field with a Hidden row, but a
  column with no row is serialized as `null` under the default `unconfigured_field_strategy = :block`; how to give
  every column a row. The jbuilder example's `only:` keeps the scaffold's columns, and the scaffold's HTML partial
  skips the fields the user may not read (a helper on `field_permissions`). `ResourceFieldGenerator` without
  `grant_all` leaves every column Hidden, `created_at` / `updated_at` and the personal-data columns included; only
  `grant_all` makes the timestamps read-only.
  <!-- pin: docs/getting-started.md#wiring-a-scaffold -->
- [Getting started](docs/getting-started.md#using-rails-8s-authentication-generator): the symptoms of a guarded
  sign-in page (the 403 page where the form should be, also after Sign out) and of a public action without
  `resume_session`; steps 5 and 6 look up the person they assign by email instead of `User.first`, which may be
  someone holding no set; a seed's `find_or_create_by!` run with nobody signed in creates a duplicate on every run
  under `config.preset = :strict` (also in the generated initializer's comment).
  <!-- pin: docs/getting-started.md#using-rails-8s-authentication-generator -->
- [Field filtering](docs/field-filtering.md#telling-the-user-what-was-not-saved): an unchanged form posts every field
  back, so "Not saved: …" named every field the user may not edit; the form renders such fields disabled (not
  submitted) and leaves out the ones they may not read.
  <!-- pin: docs/field-filtering.md#telling-the-user-what-was-not-saved -->
- The generated initializer, README and [Presets](docs/configuration.md#presets): `config.preset = :strict` does not
  close every finding. Masking with nobody signed in becomes `:hide_in_requests` (jobs and the console keep the stored
  values: the audit notes `masked_nil_user_outside_requests`), and the checklist rows that need your code are in no
  preset.
  <!-- pin: docs/configuration.md#presets -->
- [Without a current user](docs/masked-attributes.md#without-a-current-user): what each value of
  `masked_attributes_nil_user_strategy` does in a web request and elsewhere, what a web request is (and is not), the
  trade-off of `:hide_in_requests` and what `:bypass` records.
  <!-- pin: docs/masked-attributes.md#without-a-current-user -->
- [filter_parameters_integration](docs/configuration.md#filter_parameters_integration) and the GDPR guide: the patterns
  filter every `name` parameter in the app's request logs, the admin's own forms included; how to narrow them. While
  on, the columns `filter_parameters` name count as personal data for the presets, Sync, the audits and the boot
  warning.
  <!-- pin: docs/configuration.md#filter_parameters_integration -->
- [Activation conditions](docs/activation-conditions.md#ip-range-restrictions): IP lists (entries, separators, arrays
  through the API, refusal of entries that are not addresses, normalisation), hour windows (both hours or none;
  `start == end` refused; what a broken stored window does) and the model methods (`allowed_ip_list`, `hours_window`,
  `condition_problems`); [Security audit](docs/security-audit.md): the `conditions` check rows.
  <!-- pin: docs/activation-conditions.md#ip-range-restrictions -->
- [I18n](docs/i18n.md#your-models-and-columns-in-the-admin): what "fully internationalized" means and how it is
  proven; translating `activerecord.models` / `activerecord.attributes` per locale for the admin's labels, else the
  row's label, else the stored name in code; [Column Defaults Are English](docs/i18n.md#column-defaults-are-english)
  (the install migration's defaults, the admin never pre-fills them, the blank-message denial, the one-liner for
  existing rows); the locale-file lints for contributors; the `denials` and `validations` key families.
  <!-- pin: docs/i18n.md#your-models-and-columns-in-the-admin -->
- `rake permission_forge:erasure` is documented with `USER_ID`, `DRY_RUN`, `ACTOR` and `REASON`
  ([GDPR data handling](docs/gdpr-data-handling.md#running-checks-without-claude)), and `rake
  permission_forge:rls:remove` by its full name next to `rls:sync` and `rls:status`
  ([Query scoping](docs/query-scoping.md#how-the-policies-work)).
  <!-- pin: docs/query-scoping.md#how-the-policies-work -->
- The wave-1 docs of this release applied: [Using the wrong field name](docs/row-level-rules.md#using-the-wrong-field-name)
  and the other rule problems (unknown operators and mask strategies, NUL bytes, values the column cannot hold —
  refused on save, matching nothing when stored), activation conditions, variants and the merge logic, the cache scope
  every operation reports, the `RecordNotUnique` 422, the pagination rule, the raw reader table of masked attributes,
  and phone width.
  <!-- pin: test/permission_forge/docs/references_test.rb#every relative link and anchor in the docs resolves -->
- **Upgrading to 0.15 opens with a three-step checklist**, and the 0.13 path is stated once
  ([From 0.13](docs/migration-guide.md#from-013)): `permission_forge:upgrade` is for installs older than 0.13, the
  audit runs before the deploy and RLS is re-synced after it; the README, this section's intro and its Removed entry
  link there (field test round 7, A#131). `docs/i18n.md` says what an English page shows for a host name without a
  translation ([Your Models and Columns in the Admin](docs/i18n.md#your-models-and-columns-in-the-admin)).
  <!-- pin: test/permission_forge/docs/upgrade_notes_test.rb#Upgrading to 0.15 opens with the three-step checklist -->
  <!-- pin: test/permission_forge/docs/upgrade_notes_test.rb#the 0.13 path is stated once, in From 0.13, and the rest link to it -->
- [Wiring a scaffold](docs/getting-started.md#wiring-a-scaffold) says what to change in the scaffold's migration:
  `owner:references` writes `foreign_key: true`, a foreign key to a table `owners`, so the first insert failed on
  SQLite (`no such table: main.owners`); the guide points it at the users table (`foreign_key: { to_table: :users }`)
  (field test round 8, A#13).
  <!-- pin: docs/getting-started.md#wiring-a-scaffold -->

## [0.14.1] - 2026-10-14

### Security

- **The admin screens and the API keep checking the CSRF token on Rails 8.2.** Rails 8.2 can verify a request by the
  browser's `Sec-Fetch-Site` header, and `config.load_defaults 8.2` selects `:header_only`, under which a plain-HTTP
  request without that header is not checked at all. The engine's controllers now always use
  `:header_or_legacy_token`: the header decides when the browser sends it (a cross-site request is refused), and
  without it the token is required, as before. One change on Rails 8.2 the engine cannot avoid (Rails accepts it under
  both strategies): a request the browser marks `Sec-Fetch-Site: same-site`, which includes a page on another subdomain
  of your site, passes without a token. Rails 7.1 to 8.1 are unaffected.

### Fixed

- **On Rails 8.2 (main), a Redis that cannot be reached no longer counts as a done invalidation.** Rails 8.2's
  `RedisCacheStore#write_multi` answers the same value whether Redis took the entries or not, so an edit to a Permission
  Set whose holders are invalidated in bulk (two `write_multi` calls per 500 holders) was taken as confirmed while Redis was
  down: nothing was retried, owed or reported through `on_cache_failure`, and the holders kept their cached permissions
  until `cache_ttl`. A batch now counts as written only when the store also handed no error to its `error_handler`
  meanwhile; Rails 7.1 to 8.1 already answered `nil` for it. PermissionForge puts a wrapper in front of the
  `error_handler` of a store it writes a batch to: your handler is still called for every error, with the same
  arguments. The number of Redis round trips does not change.

## [0.14.0] - 2026-10-14

This release closes the findings of a pre-release security review. Several defaults change: each is listed under
**Changed** with its opt-out, and [Upgrading from 0.13](#upgrading-from-013) lists what to check. No migration is needed.

### Security

- **Conditional permission sets are evaluated for the request that reads the permissions.** A set gated on a
  session flag (MFA), an IP allowlist or login hours was evaluated once, when the user's hash was built, and that
  hash was cached per user: for up to `conditional_set_cache_ttl` every other session, IP or job of the same user
  got the grants (or the lockdown) of whichever request built it. The cache now keeps one base entry per user (the
  unconditional sets, plus the user's conditional sets and their conditions) and one variant per combination of
  conditional sets a request context selects, in a slot of the base key (`<key>_c_<1..63>`); every read evaluates the
  current context. A variant is verified against the user's invalidation stamp when it is stored and, on every read,
  against the base entry it was built for (`variant_of`: a digest of the base entry's token and the set ids), so an
  invalidation removes only the base entry: the variants it leaves can no longer be read and expire with
  `conditional_set_cache_ttl`. `DataSubjectErasure` removes every slot of the person's keys (the variants hold the
  profile), and `rake permission_forge:cache:clear` removes them too, found through a small index entry
  (`<key>_c_index`) written before a variant is stored.
  `permissions_hash` keeps its format, and a user without conditional sets costs what it did (one store read, no
  resolver call).
- **Strict mode keeps conditional Muting Permission Sets.** With `conditional_sets_strict_mode` and no request
  context (the resolver returns nothing, or neither an IP nor session flags: a job, the console), conditional
  *muting* sets now still apply and only conditional *granting* sets are dropped. Before, both were dropped, so a
  missing context removed a lockdown. With a request context, a conditional muting set whose condition cannot be
  judged also applies in strict mode: an IP allowlist when the request has no IP (a proxy that strips it), a session
  flag when the context has no `:session_flags` at all. Granting sets are unchanged.
- **Masked in one set and Hidden in another no longer unmasks.** A field Masked in one Permission Set and Hidden
  (read off) in another was merged as readable and unmasked, in either order: getters, `as_json` and
  `FiltersResponseAttributes` returned the plaintext. Only rows that grant read now decide the mask and its strategy;
  a Hidden row never votes. The admin's Effective Access uses the same merge (`FieldPermissionMerger.merge_row`).
- **STI subclasses obey their base class's Resource.** A subclass of a protected model (`VipCustomer < Customer`)
  looked up a Resource by its own name only, so `find_by`, `permission_scoped`, auto-scoping and `has_many`
  traversal returned rows the `Customer` rules deny, and its fields were unconfigured. `PermissionForge::ResourceChain`
  now resolves a class to its own Resource entry and every ancestor's up to `base_class`: the rules of all of them
  apply; a `view_all`/`modify_all` bypass skips only the rules of the entry that grants it; a field is as closed as the
  strictest entry that configures it, and an entry that does not grant read hides every field the chain configures.
  Only single-table inheritance forms a chain. Rules on a Resource named after a subclass apply to queries through
  that subclass, not through the base class, and are not part of the RLS policy (reported in `skipped_rules`).
- **Muting a Resource's read hides its fields.** A Muting Permission Set that revoked read on a resource left every
  field readable through getters, `as_json` and the response filter. Fields of a resource whose read is muted are now
  forced to `read_access: false, edit_access: false`, including variants and implicit virtual fields; this also
  blocks them on create through `PermitsAttributes`. Muting a resource's edit still mutes only the flag. A muting
  field row that mutes read now mutes edit too (the API could write a row with `read_access` alone, which hid the
  field but left it writable). A muting resource row naming an STI base reaches the entries of its subclasses the
  person holds (CRUD flags, View All / Modify All, actions and field rows), so `can_*?` and the controller guard on
  `VipCustomer` follow a muted `Customer`; a row naming a subclass reaches that subclass alone.
- **`PermitsAttributes` fails closed on shaped values and nested payloads.** A non-editable key whose value was a
  Hash or an Array of Hashes (a json column, or `email: { name: 'x' }`) was kept when an inner key matched an editable
  parent field, and a nested payload for a child model the user was never granted was filtered against the parent's
  fields. Now a key the user cannot edit is dropped whatever its value; only `<assoc>_attributes` for an
  `accepts_nested_attributes_for` association recurses, record by record, against the child model's own Resource; a
  child model absent from the user's permissions drops the payload (see `nested_attributes_parent_fallback` under
  Changed); non-record elements are dropped. A nested record keeps its `id` only when the id names a row the child
  model's row-level rules let the user reach (one query per payload); otherwise the whole record is dropped. A child
  model without `PermissionScopedFindable` is left to Rails.
- **The JSON API's CSRF check runs before `api_auth`.** `protect_from_forgery with: :null_session` ran after the
  authentication callbacks, so a cross-site form post carrying an admin's cookies was authenticated against the real
  session and its change went through. The check is now prepended: a forged request reaches `api_auth` with an empty
  session and cookie jar. Token or header authentication is unaffected. If your `api_base_controller_class` declares
  `protect_from_forgery with: :exception`, the API controllers use `:null_session` instead, and same-origin
  JavaScript that relies on the session must send `X-CSRF-Token`. `:null_session` does not empty the raw `Cookie`
  header, identities computed by middleware, or browser-cached HTTP Basic credentials (see `docs/admin-api.md`).
- **The admin and the API reach people by id only within `user_list_resolver`.** A person the resolver leaves out
  (for example another tenant's user) is now not found (404) on the person page, erasure, assignment, restore, group
  membership, bulk assignment and the API's assignment endpoints, and on every path that takes an assignment or
  membership id (end date, Keep, Remove, Undo, removing a group member, the API's `DELETE …/users/:id`). Lists of a
  set's holders still show every holder.
- **The `is_editable` lock covers what a record holds.** The API checked only the record's own flag, so children of a
  locked Permission Set or Resource could be created, changed or deleted, and holders added. A locked Permission Set
  now gains no resources, fields, rules, actions or holders; a locked Resource keeps its fields, rules and actions; a
  locked Permission Set Group keeps its name, members and list of sets. Refusals are 403 / an alert, recorded as
  `admin.lock_refused`. Narrowing access is always allowed and widening it is refused, in the direction the set
  works (`Admin::EditableLock.widens_access?`): on a granting set holders can be removed and end dates set or moved
  earlier; on a Muting Permission Set holders can be added and end dates cleared or moved later, and "Remove all
  access" keeps a person's locked muting sets and says so. The group page cannot move a set out of a locked group,
  and saving a set leaves the fields of a locked Resource as they are.
- **Auto-applied masking reaches every process.** `MaskedAttributes` was mixed into a model only in the process that
  committed its first `Resource` row (and at boot); other web and job processes served its columns unmasked until
  restarted, and a development code reload dropped it. The committing process now writes a token to the cache store,
  and every process checks it at the start of each request or job (one store read; the Resource names are re-read only
  when it changed). Renaming a Resource to a new model is covered. This needs a shared cache store: under `:memory`
  or a null store other processes pick a new model up at their next boot. The token is written with no expiry (also
  under a store-wide `expires_in`), and a process that finds none writes a new one, so an evicted token costs one
  query per process, never a model left unmasked. Two rows for a new model committed together announce it. When the
  store does not answer, a process stops reading it for 30 seconds (then one request per process probes it) and logs
  once per outage; a token the store did
  not take is written once it answers again, and a store that raises never makes the `Resource` save raise. A model
  whose table cannot be read when masking is applied is no longer left unmasked silently: it is logged with a
  SECURITY warning and retried at each request or job.
- **RLS `view_all` bypass respects `Resource.is_active` and the row's tenant** (PostgreSQL, opt-in). Deactivating a
  view_all row stopped the application's bypass but not the policy's, and a view_all grant in one tenant bypassed the
  rules on every tenant's rows. The bypass now requires an active resource row and, with tenancy on, one in the row's
  tenant (a row with no tenant gets no bypass), and a rule set applies only while its resource row is active, read live
  by the policy. `RlsPolicyGenerator::GENERATOR_VERSION` is 5: existing installs see a drift warning until they run
  `rake permission_forge:rls:sync`.
- **`inspect` and `pretty_print` show what the getters return.** A masked record in a log line, an error report or a
  console printed its masked and hidden values in full. They now go through the field guard (Rails 7.1 to 8.1), are not
  audited reads, and never raise: a read, or Rails' formatting of the value, that fails shows the hidden value.
  `*_before_type_cast`, `*_in_database`, `attributes_for_database`, the dirty-tracking helpers, `Marshal`, `pluck` and
  SQL aliases still read raw values (documented).
- **A declared virtual field is editable only when the resource grants edit.** Under
  `extra_fields_default_access = :grant`, a read-only user could write a declared extra field. The implicit entry
  now follows the resource's `read_access` and `edit_access`.
- **The data-subject erasure's audit-label scrub stays in the current tenant.** With a tenant set (the admin UI), a
  tenant admin could clear a person's name labels in every tenant's audit log. With no tenant set
  (`rake permission_forge:erasure`) it still covers every tenant.
- **Destroying a user removes their assignments and memberships in every tenant**, each through its callbacks
  (audited, cache invalidated). Rows in other tenants stayed behind with a `user_id` that a reused id could inherit.
- **`ExpiredAssignmentCleaner` re-reads each assignment under a row lock** before destroying it; an assignment
  renewed while the clean-up ran was deleted anyway.
- **A host `User` method can no longer replace one of the gem's private helpers.** A user model with its own
  `read_permissions` or `context_hash` (two of 33 unprefixed private names the `PermissionedUser` concerns added)
  replaced the gem's: cache hits could raise, or an MFA-gated Permission Set applied without the flag. The same held
  for `guard` and `hidden_attribute?`, which `MaskedAttributes` added to every protected model. Every private method
  the gem adds to a host model now starts with `pf_`, and guard tests keep it so (see Changed).
- **Admin preference cookies (`pf_theme`, `pf_help`) are `Secure` when the admin is served over HTTPS.**
- **Crafted input answers 4xx instead of 500.** A String where a form section is expected, a Hash where an id or a
  tab is, out-of-range pages, ids and dates, NUL bytes in text or attribute hashes, blank names, and a backslash or
  control character in `return_to` are refused (400/422) or ignored. An unreadable `expires_at` is refused instead of
  creating a permanent assignment.
- **Nothing a request left set in the gem's per-execution state can reach the next request on the same thread.** At
  the end of every executor run (request, job), whatever the run added to `PermissionForge::ExecutionState` (the
  `without_permission_scope` flag, re-entrancy guards, masking escape hatches, the audit context) is removed, and
  nothing is ever written back. The scoping and masking flags stay per fiber under every `isolation_level`: an
  Enumerator paused inside `without_permission_scope` never leaves the rest of the request unscoped.
- **The getting-started guide no longer suggests a thread-local user.** Its `current_user_resolver` example read
  `Thread.current[:current_user]`, which nothing clears between requests on a reused thread: a request that did not
  set it (unauthenticated, an error path, a job) resolved the previous request's user and got that user's
  permissions. The guide now uses `ActiveSupport::CurrentAttributes` and says why. If you copied the old example,
  change it.

### Changed

- **Cache keys move to the `v2:` namespace** (`pf:v2:user_<id>`, `pf:v2:tenant_<t>_user_<id>`, variants
  `…_c_<1..63>`; `Cache::UserKeys`), and `user.permission_cache_key` returns the new key. An invalidation
  also removes the 0.13 keys (until 0.15), but a 0.13 process cannot reach a 0.14 entry: see step 1 of
  [Upgrading from 0.13](#upgrading-from-013).
- **`request_context_resolver` runs on every permission read of a user who holds a conditional set.** It must be
  cheap, return `{}` (or anything with `#to_h`) where there is no request (a resolver that raises there raises on
  every such read), and must not read the permissions of the user it resolves for (a masked attribute of the
  current user, a `can_*?`): such a read raises `PermissionForge::ConfigurationError`.
- `regenerate_permissions` builds the base entry and, when the request context selects conditional sets, the
  variant, and returns the hash for the current context. The raw entry under `user.permission_cache_key` is the base
  (unconditional sets) plus `:conditional_sets` for a user who has any.
- A user who holds more than 6 conditional sets (`ConditionalSets::MAX_CACHED_SETS`) has the per-context variants
  built per request and kept on the instance, never cached: one rebuild per request for that user.
- **The strategy options are validated when set**: `nil_user_strategy`, `response_filter_nil_user_strategy`,
  `masked_attributes_nil_user_strategy`, `masked_write_protection`, `action_guard_nil_user_strategy`,
  `admin_tenantless_access`, `unconfigured_action_strategy` and `extra_fields_default_access`. A String is taken as its Symbol (`'block'` is
  `:block`) and any other value raises `ConfigurationError` in the initializer. Before, a String was read as an
  unknown value: `response_filter_nil_user_strategy = 'block'` meant `:bypass`, and `nil_user_strategy = 'raise'`
  meant `:bypass` in `find_by`. The other options' unknown values failed closed; they now raise instead.
- **`api_require_authorization` defaults to `true`.** Until both `api_action_authorization` and
  `api_assignment_authorization` are set, API changes and assignments are refused (403, `api.auth_failed`). Opt out
  with `config.api_require_authorization = false` (the boot warning and `rake permission_forge:audit` still report it).
- **With `tenant_model` set, admin and admin API requests that have no current tenant are refused (403)**, recorded as
  `admin.auth_failed` / `api.auth_failed` with reason `tenant_missing`. Set the tenant in `base_controller_class` /
  `api_base_controller_class` (or middleware). Opt out with `config.admin_tenantless_access = :allow`: tenant-less
  requests then read, change and delete existing records of every tenant; creating a record still needs a tenant.
  A boot warning and the audit finding `tenantless_admin` flag tenancy with a default `ActionController::Base` base.
- **`nested_attributes_parent_fallback` defaults to `false`.** A `<assoc>_attributes` payload for a child model the
  user has no Resource entry for is dropped. `true` filters it against the parent's fields instead (not recommended;
  reported by `rake permission_forge:audit` as medium). The other `PermitsAttributes` changes above apply either way.
- **The private helpers the gem adds to host models are `pf_`-prefixed** (`PermissionedUser`'s 33, for example
  `pf_read_permissions`, `pf_context_hash`, `pf_invalidation_stamp_key`; `MaskedAttributes`' `pf_guard`,
  `pf_guarded_user`, `pf_hidden_attribute?`, `pf_guard_attributes_hash`). A host override of a former name
  (`invalidation_stamp_key`, `resource_permissions`, `context_hash`) no longer takes effect: override the public
  methods (`permissions_hash`, `regenerate_permissions`, `invalidate_permissions`, `permission_cache_key`) instead.
  `active_non_expired_permission_sets` stays as a private alias until 1.0.
- **`PermitsAttributes` keeps a nested record's `_destroy` when the user may delete the child model**: the
  `delete_access` of the entry that model answers to (its own, or its nearest STI base's when it has none; the
  parent's under `nested_attributes_parent_fallback`). It used to drop `_destroy` for every user. Without that access
  it is dropped and reported in `params.filtered` as `<assoc>_attributes.*._destroy`; a record whose `id` the child's
  rules deny is still dropped whole.
- **`NotAuthorizedError#message` (and `to_s`, `full_message`) is always a String**: the rule messages joined by
  `', '`, the `:message` of a Hash, or the class name. Read the structured value from `#details`. An error built with
  keywords only (`new(user:, record:)`) reads as the class name, so the user's `inspect` never reaches the message.
- `config.user_list_resolver` is the boundary of the people the admin and the API can reach by id, not only the
  picker list. The default resolver lists every user, as before.
- Permission Set, Permission Set Group, field and action names must not be blank when a row is created or renamed
  (422 in the API). Rows already blank stay editable in their other attributes. Blank names returned by
  `extra_fields_for_permissions` are skipped (and logged) when fields are generated.
- A Permission Set's group id must name an existing group of the current tenant.
- `api_assignment_authorization` receives `user_ids` as an Array cast to the user key's type (Integers for integer
  keys) on every endpoint.
- The API's `POST /permission_sets/:id/clone` makes an editable copy (editable rows), outside a locked group, like
  the admin's Duplicate. Cloning or duplicating a Permission Set Group makes an editable group whose copied sets and
  rows are editable too. Clone names that are not text fall back to "<name> (Copy)".
- A permission-hash rebuild reads its rows in a fixed number of queries (7; 8 when an assignment names its grantor)
  instead of about four per resource (10 sets with 20 resources each: 828 queries before).
- The holders of a changed Permission Set are invalidated by id, in slices of 500, with one multi-key stamp write
  and one multi-key removal per slice and no read (`Cache::Base#write_many` / `#expunge_many` / `#delete_many`;
  `RailsCache` uses the store's `write_multi` where it has it: Redis pipelines it, Solid Cache writes one statement).
  For 10,000 holders on local Redis this is 40 round trips and about 0.45–0.55 s, whatever the size of their cached
  hashes and the number of conditional sets they hold, instead of 40,000 to 50,000 round trips. The per-user path
  (`User#invalidate_permissions`) is still used when the user model overrides `invalidate_permissions`,
  `permission_cache_key` or the private `pf_invalidation_stamp_key`, when something subscribes to
  `permissions.invalidated`, or inside a snapshot transaction. A delegating wrapper around the cache backend must
  forward these methods' blocks (they carry errors into the failure report).
- A permission hash merges resources, fields, actions and rules in id order (sets keep `created_at, id`). Before,
  rows within a set came in query-plan order. Only ties can change: when two fields map to one variant (`customer_id`
  and `customer_uuid`) the older row's `mask_strategy` wins on every database (on SQLite it was the alphabetically
  first), and the order of keys, rules and actions in the hash may differ. Snapshot tests of the JSON may need
  updating.
- `BulkPermissionSetAssignment` invalidates each assigned or revoked user once, after the commit. `invalidated`
  counts only users whose assignment changed, and is `nil` when the call runs inside a caller's transaction.
- A cache store that raises (no failsafe) during a rebuild no longer makes `permissions_hash` raise: the request uses
  the hash it built and nothing is cached. A store that raises on a plain read still raises.
- `rake permission_forge:erasure` says what it removes and what it keeps.
- Internal APIs: `ExtraFieldDefaults.call` takes `entry:` instead of `fields:` (`IMPLICIT_ENTRY` is replaced by
  `ExtraFieldDefaults.implicit_entry(permissions)`); `AttributeAccessGuard.call(resource_name:)` accepts the chain of
  names a class answers to; `RlsPolicyGenerator#call[:skipped_rules]` gains reason `:sti_subclass_resource`;
  `Engine.apply_masked_attributes_to_managed_models` returns `true`/`false`.
- Documentation: the README has a production hardening checklist of every default that fails open and how to close
  it, and the guides no longer claim more than the code does (the API's CSRF protection, `user_active_check`, which
  does not remove access, `on_erasure` timing, RLS outside the application, which `find_by` calls apply rules,
  resource CRUD flags, which are enforced where you call `can_*?` or use `ControllerActionGuard`, rules across sets,
  which intersect, log parameter filtering, which is on by default, the benchmarks' Redis/Oj claims, and the
  compliance guides).

- **The models live in `app/models/permission_forge/` and are autoloaded by your application** (previously
  required by the gem at `require` time). They read the configuration when they load, right after
  `config/initializers`, so `config.user_class`, `config.audit_user_class` and `config.tenant_model` apply without
  any re-declaration; in development they reload with your code. Configure PermissionForge in `config/initializers`:
  a setting changed later (in `after_initialize`, a console) does not reach a class that has already loaded (in
  production every class, eager-loaded at boot) and PermissionForge logs a warning naming the setting and the
  classes.
  - A `PermissionForge::...` model cannot be referenced before the application has booted: not from the top level
    of a file in `config/initializers`, an engine or railtie initializer, or a file required from
    `config/application.rb` (the boot fails with a `NameError` that says so). There, `defined?(PermissionForge::Resource)`
    and `safe_constantize` answer `nil`. Reference a model from a method (a model, controller, job or rake task).
    To change a class (include a module, add a callback), use `Rails.application.config.to_prepare` or
    `Rails.autoloaders.main.on_load('PermissionForge::PermissionSet') { |klass, _| ... }`, which run again after every
    code reload; `config.after_initialize` runs once, so a change made there is lost at the first reload in
    development: use it only to read.
  - Outside a Rails application, `require 'permission_forge'` no longer defines the model classes.
- **`ActiveRecord::Base` now loads after your `config/initializers`, as Rails intends.** Before, the gem loaded it at
  `Bundler.require`, so `config.active_record.*` settings made in an initializer (including every
  `config.active_record` value in `config/initializers/new_framework_defaults_*.rb`, such as
  `belongs_to_required_by_default` and `partial_inserts`) were silently ignored, and `config.filter_parameters`
  never reached `ActiveRecord::Base.filter_attributes`. They now take effect: check them before upgrading.
  Consequence you will see: attributes matching `config.filter_parameters` print as `[FILTERED]` in `#inspect`,
  `pretty_print` and error reports. With the default `gdpr_defaults` and `filter_parameters_integration` that
  includes the GDPR patterns, so `name`, `email`, `first_name`, `phone`, `address`, `city`, … of every model,
  PermissionForge's own `name` columns included (`#<PermissionForge::PermissionSet ... name: [FILTERED]>`). To keep
  them visible in the console, set `config.filter_parameters_integration = false` or narrow `config.filter_parameters`.
- PermissionForge's associations state `optional:` explicitly and no longer follow `belongs_to_required_by_default`:
  an assignment needs its user and every permission row needs its tenant (when tenancy is on) whatever that setting
  says; the parent associations stay optional, as before (the foreign keys hold). Only a host that set
  `belongs_to_required_by_default = false` sees a difference: a user-less assignment or a tenant-less row is now
  refused by validation.
- The default GDPR field patterns match the short stems `tel`, `city`, `dob`, `fax`, `mobile` and `zip` as a name
  segment (`home_tel`, `tel2`, `telNumber`, `city_name`, `cityName`, `zipcode`), not inside another word: `capacity`,
  `hotel_id`, `telemetry_enabled`, `automobile_id` and `gzip_enabled` are no longer masked by `gdpr_defaults`,
  reported by the GDPR audit or filtered from logs. A name that glues a stem to another word (`homecity`, `telno`)
  is no longer matched either: add what your schema needs to `config.gdpr_field_patterns`. `ethnicity` and
  `telegram_*`, which only matched by accident, now have a pattern of their own. The same patterns serve
  masking detection and `filter_parameters`, so both change together.
- `PermissionForge::RESOURCE_NAME_FORMAT` is the one definition of a Resource name (`Resource::NAME_FORMAT` and
  `ControllerActions::RESOURCE_FORMAT` point at it); `PermissionForge::MODEL_NAMES` lists the nine models.
- **Validators of a masked model judge the stored value of the attribute they validate.** Before, they read the
  masked getter: under `masked_attributes_nil_user_strategy = :hide`, `create!`/`update!` with nobody signed in failed
  "can't be blank", and a signed-in user who reads a masked or hidden column failed format or presence checks on any
  save, while uniqueness was checked against the mask. Only that attribute is read raw, only while the validators
  run; other getters and a custom `validate` block read masked. Errors still show what the user reads:
  `errors.details` values and `%{value}` are the masked value, or absent for a hidden column.
- **Inside `PermissionForge.without_permission_scope`, with nobody signed in, `find_by`, `find_by!` (so
  `authenticate_by`) and `permission_scoped` apply no rules whatever `nil_user_strategy` says** (before: `:deny`
  returned nothing, `:raise` raised). Reported as `rule.bypassed` (`scope_suspended`). The block is the host's
  explicit opt-out, so wrap trusted code only, never code an anonymous request reaches; a signed-in user's lookups
  still apply their rules. The gem's own scope suspensions (holders of an assignment, a cache clear, the record an
  audit event names) no longer count as the host's, and nobody signed in gets no bypass inside them.
- **`masked_attributes_nil_user_strategy = :hide` no longer hides the user model** (`user_class` and its subclasses)
  when nobody is signed in: authentication reads it before anyone is signed in, so with a Resource row for the user
  model nobody could sign in. Every other masked model still hides. The consequence: with nobody signed in the user
  model's columns, password digests included, read as stored, so do not render it with no current user
  (`permission_forge:audit` reports `user_model_unmasked_without_user`). `explain_all` reports
  `:no_user_user_model_exempt`.
- The install generator writes a short initializer (148 lines, was 430): `action_guard_nil_user_strategy = :deny`,
  `conditional_sets_strict_mode = true` and `cache_backend = :rails_cache` set, `config.preset = :strict` and
  `masked_attributes_nil_user_strategy = :hide` offered commented with what each costs, and the integration points.
  Every option stays documented in docs/configuration.md, and the library defaults do not change. Existing installs
  are not affected. A new install no longer assigns its own `ignored_fields` list, so it keeps the library's frozen one (`+=` works, `<<` raises).
- Auto-applied masking no longer reads the cache store at every request or job when `auto_apply_masked_attributes`
  and `mask_virtual_attributes` are each a list of models or off (before: one read per request or job), and
  committing a `Resource` row then writes no masking token; with both off the per-request check reads nothing.
  `:auto` is unchanged. The guides now recommend `include PermissionForge::Concerns::MaskedAttributes` in each model
  with `auto_apply_masked_attributes = false` in production.
- A name in an `auto_apply_masked_attributes` or `mask_virtual_attributes` list that is no model in the process is
  now logged as a SECURITY warning (once per name) and retried at the next request or job, instead of counting as
  masked.
- Internal APIs: `PermissionForge::Engine` only wires initializers and hooks; it no longer extends `BootChecks`,
  `MaskedModels` or `QueryScopingWarnings`. `Engine.try_apply_masked_attributes` / `try_mask_virtual_readers` are
  `MaskedModels.apply_concern` / `mask_virtual_readers`, `Engine.run_boot_checks` is `PermissionForge::BootChecks.run`,
  and `MaskingSync.named!` takes the "another row has this name" answer as a block.
  `Engine.apply_masked_attributes_to_managed_models` stays as a deprecated delegator (see Deprecated).
- The audit context set by `PermissionForge.with_audit_actor` (or `Audit::Context.with`) around code that runs an
  executor run (an inline ActiveJob in a console or rake task) is kept after that run. Before, it was emptied at the
  end of the run, and the changes after the job were recorded without the actor. A request or job still ends with an
  empty context.
- A cache failure reported in another fiber of the same thread (an Enumerator iterated with `next`) now counts for
  the `Cache::Failure` check around it, so such an invalidation is reported as unconfirmed instead of silently passing.
- `PermissionForge::RLS` no longer calls `ActiveRecord::Base.connection` (soft-deprecated from Rails 7.2; raises
  under `ActiveRecord.permanent_connection_checkout = :disallowed`). `with_user`, `sync!`, `remove!`, `drift_report`
  and `postgres?` use `connection_pool.with_connection` and give back a connection the thread did not hold;
  `set_user!` / `clear_user!` keep using the connection the thread keeps (`lease_connection`).
- `ControllerActions.guarded?` raises `ConfigurationError` when a controller's before_action chain cannot be read
  (`_process_action_callbacks`), instead of reporting the controller as guarded. The admin action catalog leaves such
  entries out (logged once); `SecurityAudit` then reports `action_guard_missing`.
- The `find_by` / `find_by!` override on models with `PermissionScopedFindable` finds its record with
  `where(...).take` instead of a relation's `find_by` (same query; no reliance on how Rails routes `Relation#find_by`).
- Admin UI: the field drawer, audit event and rule builder pages read from `Admin::FieldDetail`,
  `Admin::AuditEventDetail` and `Admin::RuleBuilder`; no admin markup is marked safe by hand (a test bans
  `html_safe`, `safe_concat`, `<%==` and `raw` in `app/` and `lib/`); `pf_admin.js` uses `const`/`let` and builds no
  markup from strings.

#### Upgrading from 0.13

No migration is needed. Check each item that applies to your app:

1. **Every app: clear the permission cache once.** When every process runs 0.14 and the last 0.13 process is gone,
   run `bin/rails permission_forge:cache:clear ACTOR="..." REASON="deploy 0.14"`. During a rolling deploy a 0.13
   process cannot invalidate a 0.14 entry, so a change made there could stay cached until `cache_ttl`; running the
   task earlier does not help, since a 0.13 invalidation after it would miss the new entries again. Every user's
   entries are removed (both versions', and the variants), by key pattern where the store can (Redis, memory, file)
   or user by user; the cache is cold afterwards, one rebuild per user on their next request. User by user (Solid
   Cache, Memcached), a user who had a per-context variant stored costs 64 more keys per cache key (10,000 such users
   took about 7 s on local Redis), and each removed key is written as an empty entry, which Solid
   Cache keeps as a row until it trims its table.
2. **JSON API enabled?** Set `api_action_authorization` and `api_assignment_authorization`, or API changes are
   refused with 403. To keep 0.13's behaviour, set `api_require_authorization = false`.
3. **Multi-tenant (`tenant_model` set)?** Make `base_controller_class` (and `api_base_controller_class`) a controller
   that sets the current tenant, or the admin answers 403. `admin_tenantless_access = :allow` restores 0.13's
   behaviour.
4. **Nested attributes through `PermitsAttributes`?** Give each child model its own Resource entry, or set
   `nested_attributes_parent_fallback = true`.
5. **Code reading `NotAuthorizedError#message` as an Array or Hash?** Use `#details`.
6. **PostgreSQL RLS?** Run `rake permission_forge:rls:sync` (with eager loading, so subclass rules are reported).
7. **Controllers using `ControllerActionGuard` with `nil_user_strategy = :bypass`?** Signed-out requests still pass
   mapped actions. New installs set `action_guard_nil_user_strategy = :deny`; consider setting it.
8. **Several app processes?** Use a shared cache store (`:rails_cache` over Redis, Memcached or Solid Cache) so
   auto-applied masking reaches every process.
9. **`PermissionForge::Cache::RedisCache` referenced?** It is removed; use `cache_backend = :rails_cache` with
   `redis_cache_store`.
10. **STI subclasses of protected models?** They now obey the base class's rules and fields; check that users who
    should read them still can.
11. **Conditional Permission Sets?** Check that `request_context_resolver` is cheap, returns `{}` outside a request
    and reads no permissions; consider `conditional_sets_strict_mode = true`.
12. **Anything in `config/initializers` (or an engine/railtie initializer, or a file `config/application.rb`
    requires) that names a `PermissionForge::` model at the top level?** The models are autoloaded after the
    initializers now, so the boot fails with a `NameError`. Move the code into `Rails.application.config.to_prepare`
    or `Rails.autoloaders.main.on_load('PermissionForge::PermissionSet')` (they run again after a reload, so keep
    them idempotent), or into a method. Configure PermissionForge only in `config/initializers`; a later change does
    not reach a loaded class and is logged.
13. **`config.active_record.*` in an initializer or in `new_framework_defaults_*.rb`?** It now applies (before it was
    ignored in an app with PermissionForge installed): check `belongs_to_required_by_default`, `partial_inserts` and
    the rest before deploying.
14. **`#inspect` shows `[FILTERED]`?** `config.filter_parameters` now reaches `ActiveRecord::Base.filter_attributes`,
    and the GDPR patterns are part of it. Narrow `config.filter_parameters`, or set
    `filter_parameters_integration = false`, if you need the values in a console. The patterns for `tel`, `city`,
    `dob`, `fax`, `mobile` and `zip` now match a name segment only: check your schema with
    `rake permission_forge:audit` and add what you lost to `config.gdpr_field_patterns`.
15. **Calling `PermissionForge::Engine.apply_masked_attributes_to_managed_models`?** It warns through
    `PermissionForge.deprecator` and is removed in 0.15: call `PermissionForge::MaskedModels.apply(only:)`. Other
    `Engine` helpers (`try_apply_masked_attributes`, `try_mask_virtual_readers`, `run_boot_checks`,
    `apply_tenant_scoping_to_models`, `rebind_configurable_associations`) moved or are gone (see Removed).
16. **Calling `PermissionForge::RLS.connection`?** It was undocumented and is removed.
17. **Models with `masked_attributes_nil_user_strategy = :hide`, or code under `without_permission_scope`?** Validators
    now read stored values; the user model is not hidden with nobody signed in; `find_by` / `permission_scoped`
    inside `without_permission_scope` apply no rules when nobody is signed in. Do not include
    `PermissionScopedFindable` in your user model.
18. **Large app?** Consider `config.preset = :strict` (the production hardening checklist in one line, see
    docs/configuration.md#presets) and, in production, `include PermissionForge::Concerns::MaskedAttributes` in each
    model with `auto_apply_masked_attributes = false` (no cache-store read per request).
19. **`current_user_resolver` reading `Thread.current[:current_user]` or a class variable?** Use
    `ActiveSupport::CurrentAttributes` (see Security above).

### Added

- `rake permission_forge:cache:clear` (`Services::PermissionCacheClearer`): removes every user's cached permissions
  in every tenant, by key pattern where the store can (verified by writing and reading back canary keys) or
  through the bulk invalidation of every user. Records one `cache.cleared` event per tenant plus one without a
  tenant. The cache is cold afterwards. On an in-memory store (`:memory`, `:memory_store`) it says that only its own
  process's store was cleared.
- `PermissionForge::ConditionalSets` and `Concerns::PermissionsPerContext` (per-context selection);
  `Cache::Base#read_many` (`RailsCache`: one `read_multi`), `#clear_entries` / `#purge_entries`.
- `PermissionSetConditionEvaluator` accepts an `IPAddr` as the request IP.
- `config.masked_attributes_nil_user_strategy` (`:bypass` default, `:hide`). With no current user, `:hide` hides
  every guarded attribute of a masked model (getters, `read_attribute`, `[]`, `attributes`, `as_json`, wrapped
  virtual readers and store accessors); the primary key and the raw paths are untouched. `rake
  permission_forge:audit` reports `:bypass` as `masked_nil_user_bypass` (medium), the Settings page lists it, and the
  generated initializer offers it commented, with the trade-off for jobs and mailers that read masked data.
- `config.action_guard_nil_user_strategy`: what `ControllerActionGuard` does for a mapped action when nobody is signed
  in (`nil` or blank follows `nil_user_strategy`; `:bypass`; `:deny`). The install generator sets `:deny`.
- `config.admin_tenantless_access` (`:deny` by default, `:allow`).
- `config.nested_attributes_parent_fallback` (`false` by default).
- `PermissionForge::ResourceChain`, the one resolver of the Resource entries a model class answers to;
  `MaskedAttributes.explain` reports it as `:resource_chain`.
- Audit-log data: `assignment.changed` carries `previous_subject_user_id` when an assignment moves to another user.
- `rake permission_forge:audit` findings `nested_parent_fallback` (medium) and `tenantless_admin`.
- `config.preset = :strict` closes the fail-open defaults of the Production hardening checklist in one line
  (`nil_user_strategy :deny`, `response_filter_nil_user_strategy :block`, `auto_query_scoping :filter_only`,
  `unconfigured_action_strategy :block`, `action_guard_nil_user_strategy :deny`, `conditional_sets_strict_mode true`,
  `mask_virtual_attributes :auto`, `extra_fields_default_access :unconfigured`, `cache_backend :rails_cache`) and keeps
  the closed ones closed. `:compat` (the default) is the library defaults. A setting you make yourself always wins,
  in any order. `masked_attributes_nil_user_strategy` is in no preset. `rake permission_forge:audit` prints the preset
  (also `preset` in `FORMAT=json`) and reports `strict_overrides`; the Settings page shows it.
- `PermissionForge.deprecator`, an `ActiveSupport::Deprecation` registered as
  `Rails.application.deprecators[:permission_forge]`.
- `rake permission_forge:audit` reports `user_model_scoped` (the user model includes PermissionScopedFindable under
  `nil_user_strategy :deny`/`:raise`: sign-in lookups find nothing) and `user_model_unmasked_without_user` (under
  `:hide` the user model reads as stored with nobody signed in).
- `@api public` / `@api private` markers on every class and module, a `.yardopts`, and `rake yard:check` in CI; the
  supported surface is now machine-readable (README, Versioning and stability).

### Deprecated

- `PermissionForge::Engine.apply_masked_attributes_to_managed_models`: use `PermissionForge::MaskedModels.apply`;
  removed in 0.15. From this release on, renamed or removed public API is listed here and warns through
  `PermissionForge.deprecator` for at least one minor version.

### Fixed

- **A user instance kept across requests stops granting at an assignment's `expires_at`.** It kept granting from an
  expired assignment until an invalidation in its process or `reload`; the memo is now retired at the soonest
  `expires_at` that went into it.
- **The maintenance services run tenant-less under `require_tenant = true`.** `ExpiredAssignmentCleaner`,
  `DataSubjectErasure`, `StaleAssignmentAuditor` and `ConsentWithdrawalHandler` raised
  `ActsAsTenant::Errors::NoTenantSet` when run without a tenant (the setting the tenancy guide recommends); they now
  lift the tenant scope for that run (`Services::Concerns::AcrossTenants`), like the purge and the cache clearer. The
  `cleanup.expired_assignments` and `consent.withdrawn` summaries of such a run are written in each tenant concerned
  (its counts and sets) and once without a tenant (the totals), with `across_tenants: true`.
- **An unusual `Accept` header on a failing admin form was a 500** (a missing template, for example
  `Accept: application/json` on `POST /assignments`). The admin answers HTML unless the action has that export.
- **The missing audit table warning names the right step.** A fresh install booted before `db:migrate` was told to
  run `permission_forge:upgrade` (which would duplicate migrations); it now says `bin/rails db:migrate`, and names the
  upgrade generator only when no migration of the gem creates the table.
- **`attributes` keeps the primary key.** Under `unconfigured_field_strategy = :block` the guarded `attributes`
  hash left out `id`, though `read_attribute` and `as_json` never guard it.
- **`PermissionForge.cache.clear` removes only the gem's keys.** On the memory and file stores the `"pf:*"`
  String became an unanchored pattern that removed any key containing "pf" (a host's `apfx_session`), and on a
  store with its own `namespace:` it raised `NoMethodError`. It now uses `/^pf:/` there (Redis keeps the glob).
- A user cached by 0.13 with Active Record's 6.1 marshalling format (its memo is an Array) is read from the store
  again instead of raising.
- **The app boots when the database cannot be reached** (a Docker build running `assets:precompile`, a deploy during
  a failover). On Rails 7.2+ the boot checks raised `ActiveRecord::DatabaseConnectionError`. They now ping the
  database once and skip the steps that read it, with one log line; masking is applied at the first request or job
  that reaches the database.
- **The generated initializer works without a `Current` class.** `current_user_resolver` reads `Current.user` only
  when `Current` exists and answers `user`; apps without one raised `NameError` on every permission check. The
  generated `profile_builder` keeps `uuid`, as the hash contract says.
- **A user model without a `uuid` column** no longer makes `permissions_hash` raise once an assignment was made by a
  signed-in admin (`audit_trail_enabled`): `permission_set_granted_by` / `_updated_by` hold the user's uuid when it
  has one, else its id.
- **A string longer than its column is a validation error (422), not a 500 on MySQL.** Only a Permission Set's name
  had a length rule; MySQL in strict mode raised `ActiveRecord::ValueTooLong` for the other strings the admin and the
  API write. Each permission model (`Concerns::ValidatesColumnLengths`) checks the attributes being written against
  the limit their column declares (characters for a string column, bytes for a text column). A column that declares
  no limit (a `string` on PostgreSQL or SQLite) is not checked, and a longer value stored before does not block edits
  to the row's other attributes.
- `DataSubjectErasure(on_erasure:)` called inside a transaction runs the callback after that transaction commits, and
  never after a rollback. `callback_invoked` is then `nil`, and an error the callback raises is reported through
  `Rails.error` and the log.
- Moving an assignment to another user invalidates the previous holder's cached permissions too. A resource, field,
  action or rule moved to another set or resource invalidates the holders of every set it left in the transaction,
  also after a savepoint rollback or when another instance of the row commits.
- A purge run with no tenant set writes one `audit.purged` per tenant whose events it deleted (that tenant's count,
  `across_tenants: true`) plus one for untenanted rows; tenant auditors could not see the single tenant-less event.
- `cleanup.expired_assignments` stores `affected_user_count` and at most 100 ids (`affected_user_ids_truncated`)
  instead of an unbounded list, which could overflow a MySQL TEXT column.
- `POST /api/…/rules` with `is_null` / `is_not_null` and no `field_value` answered 500; the value is stored as empty.
- The admin's Effective Access sorts rows like the hash builder, so it shows the same `mask_strategy` on a variant
  tie (`PermissionHashBuilder.sort_rows`).
- The erasure and stale-assignment dry runs no longer raise on an assignment whose Permission Set is gone.
- `BulkPermissionSetAssignment` no longer counts a revocation that a callback refused.
- `ManagedIndex` keeps one per-request copy per tenant key instead of one per cache-version bump.
- The GDPR boot scan plucks field names instead of loading every unmasked `ResourceField`.
- The test suite passes on MySQL (test-only fixes for backtick quoting, DDL inside a transaction and foreign keys
  on drop); CI gains a MySQL job.
- `PermissionForge::AuditEvent` refuses `update_counters` on a relation too (`increment!`/`decrement!` take that
  path on Rails 8.2), so an audit row cannot be changed that way.
- Admin UI accessibility: every page has one h1 (drawer and confirmation titles, Permission Set and Group names),
  heading levels no longer skip, filter chips use `aria-current`, links in footers and hints are underlined, an
  existing action's key is no longer a label for a missing control, the erasure confirmation points
  `aria-describedby` at its error only when it is shown.

### Removed

- `PermissionForge::Cache::RedisCache`. It was never loaded, could not be configured and did not match the cache
  interface. Use `cache_backend = :rails_cache` with `ActiveSupport::Cache::RedisCacheStore` (or pass the store).
- `Cache::Base#json_dump`, `#json_load` and `.oj_available?`, which only `RedisCache` used.
- Internal planning documents (`docs/plan-*.md`, `docs/prd-*.md`) and the duplicate `LICENSE` file (the license
  is `LICENSE.txt`).
- `PermissionForge::RLS.connection` (undocumented).
- Internal: `HasAuditTrail.rebind_audit_associations!`, `Engine#rebind_configurable_associations`, the
  `permission_forge.rebind_associations` and `permission_forge.load_models` initializers (nothing is rebound after
  boot; the 288 "method redefined" warnings at boot under `ruby -w` are gone), `Engine.apply_tenant_scoping_to_models`
  (each model scopes itself as it loads) and `MaskingSync.boot_skipped!` (use `reset!`).

### Internal

- Rails-internals canary (`test/permission_forge/rails_internals_canary_test.rb`): one test per private
  ActiveRecord/ActiveSupport API the gem relies on, each naming the code that relies on it; CI runs it on Rails
  `main` in an allow-failure job.
- Test suite: the configuration is restored from a snapshot after every test instead of a hand-written reset; the
  SQLite suite runs in forked workers (about 30 s instead of about 2 minutes; `PARALLEL_WORKERS=1` for one process);
  the dummy app logs warnings only; no wall-clock sleeps; the suite's own Ruby warnings are gone.

## [0.13.0] - 2026-10-06

Includes the fixes for the four blockers found by the pre-release review (the first four entries under Fixed).

### Security

- **API lookups under `api_record_identifier = :id` no longer match an identifier by its leading digits.** The identifier went to the database as given, which casts `1abc` — or a uuid that starts with `1` — to `1`, so `GET /api/permission_sets/1abc` returned Permission Set 1 and a uuid could name an unrelated record. Every API lookup now goes through one method that accepts only digits under `:id` (and refuses a NUL byte under either setting, which PostgreSQL answered with a 500); anything else is a 404.
- **The compliance documents no longer claim more than the code does.** The HIPAA, GDPR, masking and security-audit guides and the three compliance skills now map each control as "what the gem evidences (with the event or feature) / what the host must add". Removed: `PermissionsRegenerator` (cache invalidation) as an audit-control row, the sentence that audit reports are "certification evidence", the withdrawn ISO 27001:2013 numbering (Annex A 2022 is used), and mappings that did not hold — expiry and allowed hours as "automatic logoff", masking as "encryption/decryption", API auth, UUID ids and pagination as "transmission security", assignments as "identity management". Nothing claims compliance or certification.
- **Symbol-named extra fields could unmask a configured field.** When a model's `extra_fields_for_permissions` returned Symbols (`%i[email]`), a name that collided with a configured `ResourceField` slipped past the collision check added in 0.10.0 and replaced the configured entry once the cache symbolized the hash — the field became readable, editable and unmasked. A muting set also could not hide a Symbol-named extra field. Names are now normalized to Strings before merging. Apps declaring Strings (`%w[...]`) were not affected.
- **A permission-hash rebuild that raced a change could cache stale permissions for the whole TTL.** A request whose cache entry was missing read the permission rows, an admin then committed a change (or revoked an assignment) and invalidated, and the request stored what it had read — after the invalidation's delete. Every invalidation now leaves a per-user stamp (written before the delete) and a rebuild checks it before reading the rows and after storing: if it moved, the stored hash is dropped and built again. Rebuilds read their rows outside ActiveRecord's query cache, and the stamp past the cache store's per-request local cache, so the check also holds inside a web request. Host apps that derive their own cache entry in a `regenerate_permissions` override should compare `permission_invalidation_stamp` the same way (see `docs/architecture.md`).
- **A configured virtual field could lose to the implicit grant, depending on which Permission Set was older.** The implicit read + edit entry for extra fields was added after each granting set. For a person with two sets containing the resource, a row in the *newer* set (say Masked, read-only) merged into the older set's implicit entry and the field stayed editable and unmasked; with the sets the other way round the row won. The implicit entry is now added once per resource, after every granting set is merged (`Services::ExtraFieldDefaults`), so a row in any of the person's sets wins. **This can reduce access** for people in that situation; the admin's Effective access page showed the stricter result all along.
- **`alias_attribute` names bypassed field-level masking on a model with `MaskedAttributes`.** For `alias_attribute :mail, :email` with `email` hidden or masked, `record.mail` returned the stored value on Rails 7.2 and later (on 7.1 when the model was in use before the concern arrived), `record[:mail]` and `read_attribute(:mail)` returned it on every Rails version unless `unconfigured_field_strategy` was `:block`, `as_json(methods: [:mail])` exposed it, and `record.mail = …` skipped the write-back protection, so a hidden `nil` read through the alias and assigned back cleared the column. An alias is now judged as the attribute it points to on every path — getter, `[]`, `read_attribute`, `slice`, serialization, setter — whenever and wherever it was declared (before or after the concern, in a subclass, on a parent with or without the concern), and otherwise does what Rails does for an alias on that Rails version. Code that reached a hidden column through its alias on purpose must use `*_before_type_cast`. See "Aliases" in `docs/masked-attributes.md`.
- **A subclass that was in use before its parent got `MaskedAttributes` kept unguarded column getters.** Rails gives each subclass its own column methods on first use; a subclass used before the concern arrived — host code touching a record during boot, or the parent's first `Resource` row created at runtime in a process that had already used the subclass — went on calling them. A normal boot was not affected. **Upgrade note:** such a subclass is now guarded like any other, under its own class name: with the default `unconfigured_field_strategy = :block` and no `Resource` rows of its own, every getter returns the hidden value, including columns readable on the parent. Give each subclass its own Resource and field rows.
- **On databases whose transactions read from a snapshot, a permission hash built inside a transaction is no longer cached.** Under REPEATABLE READ or SERIALIZABLE — MySQL's default, SQLite, and PostgreSQL inside `transaction(isolation: :repeatable_read)` or `:serializable` — a transaction keeps reading the rows as they were when it began, so a rebuild inside it could store a hash older than a change that had already been invalidated, and keep it until `cache_ttl`. Inside such a transaction the request now builds and uses its own hash and the cache store is left alone; the user object does not read the store again until the transaction has ended. `regenerate_permissions` and `invalidate_permissions` called there take effect in the cache once the outermost transaction has committed (once per user per transaction, nothing after a rollback, also when a commit callback of another record raises). Which transactions count is the new `config.snapshot_transactions` (`:auto`). **PostgreSQL at READ COMMITTED is not affected: inside a transaction everything is cached and invalidated as before** — including the known limit that a grant regenerated inside a transaction that then rolls back stays cached until the next invalidation (invalidate after a rollback). On MySQL and SQLite, permissions first read inside a transaction are built once per transaction and not cached: read them once before a loop of saves (50 saves on a cold entry are 50 builds and 350 queries instead of 1 and 7), or set the option to `false` on a MySQL that runs at READ COMMITTED. Until the commit, another instance of the same user goes on reading the entry of the committed rows. A single `transaction(joinable: false)` with nothing joinable around it is not recognised — it is what wraps a test.
- **A cache store that fails without raising no longer loses an invalidation silently.** Redis, Memcached and Solid Cache stores answer false or nil when unreachable — a delete also for "nothing there". The answers are checked: an unconfirmed invalidation is tried three times, then logged at error level, published as `cache_failure.permission_forge` and handed to `config.on_cache_failure`. Nothing is raised out of `after_commit` (a raising hook or notification subscriber is contained too). The process that failed keeps the invalidation as owed (up to 500 users), does not serve those users from the store meanwhile, and makes the invalidation when the store answers again, 25 per pass — extra effort, not a guarantee: other processes, a restart or an overflow leave `cache_ttl` as the backstop. A store that is down never widens access: requests work with the hash they build, never an empty one (an empty hash switched row-level rules off).
- **Invalidation follows the changed record's tenant, not the ambient one.** A record of tenant A saved while tenant B — or none — was ambient looked in the wrong tenant and invalidated nobody. The assigned users are loaded past the default scopes of the host's user model. A permission table without the tenant column is looked up without one instead of failing.
- **The managed-actions index is not written to the cache from inside a transaction.** A guard check inside a transaction that switched a managed action off and was then rolled back left "not managed" in the shared cache for up to 60 seconds, allowing the action for everybody under the default `unconfigured_action_strategy`. An index built inside an open transaction now stays with that request (a guard check inside a transaction costs the index's two queries each time), and a drop of the index made inside a transaction is repeated after the commit.
- **The managed-actions index is invalidated and rebuilt like a permission hash.** A request that read the rows before a new action was committed could store its older index after the commit had dropped it; and a drop the cache store did not confirm was reported but neither tried again nor avoided. Either way later requests saw the action as unmanaged and, under the default `unconfigured_action_strategy = :allow`, could run it without a grant until the index expired (60 seconds), also after the store had recovered. The index now goes through `Cache::Invalidation` and `Cache::Rebuild`: every drop writes the stamp `managed_actions_invalidation` first, a build stores the index only when that stamp did not move meanwhile (otherwise it is removed and built once more, reading past the query cache), and a drop the store does not confirm is tried again, reported and owed — until the store confirms it, the process builds the index from the database instead of reading it. Other processes may serve the old index for 60 seconds at most. `Cache::Backlog` now lists entries by stamp key (`Invalidation.owed?` takes the stamp key).
- **Nothing is cached from `rails console --sandbox`.** A grant tried out in a sandbox console was cached and outlived the sandbox's rollback.
- A request that had just rebuilt its hash read the entry back and could pick up another rebuild's not-yet-verified hash for that one request. It now keeps the hash it built and verified.
- **Row-level rule values are compared in the type of their column, on every database.** A rule's `field_value` used to reach the database as text. PostgreSQL raised on text it could not cast, SQLite compared as text, and MySQL converted it: `supplier_id equal '5_id'` matched 5, `'abc'` matched 0, and `deactivated equal 'true'` matched the rows where it was false. On SQLite `not_equal` or `less_than` with such a value matched every row. `Operators::ValueTyping` now types the value (number, boolean, ISO 8601 date/time, text, enum label → stored value). **A value the column cannot hold makes the rule match nothing**, for the negative operators too and without the `include_nulls` rows. The column is found the way the database resolves the name: any case on MySQL and SQLite, a schema or database prefix, a column in `ignored_columns`, dotted names and join rules. Not typed, as before: array, uuid and json columns, the table alias of a self-join, and the row id pseudo-column (`_rowid`, `rowid`). See "How Values Are Compared" in `docs/row-level-rules.md`, and **Upgrading** below for what changes per database.
- **A rule's `join_type` is looked up in an allow-list.** It was passed to `Relation#send`, so a rule row written past the model's validation — the rule tables can be shared with other applications — could call any relation method: `send` with a `field_accessor_path` of `delete_all` emptied the table, `unscope` dropped the rules applied before it. Anything but `joins`, `left_joins`, `left_outer_joins` (or nothing, blank or `filter`, which mean a filter on the model's own table) now raises `PermissionForge::ConfigurationError` in `find_by`, `find_by!` and `permission_scoped`.
- **`contains`, `not_contains`, `starts_with`, `ends_with` match `%`, `_` and `\` literally on SQLite, and on MySQL under `NO_BACKSLASH_ESCAPES` with the trilogy adapter.** The SQL had no `ESCAPE` clause, so `not_contains '50%'` let rows containing `50%` through. (With the mysql2 adapter a text value raises in that mode, as before.)
- **RLS policies select the rows the application layer selects, and never more.** String operators compile to `ILIKE` on the column itself (they were case-sensitive, so `not_contains 'acme'` left `ACME` rows visible, and cast `char(n)` to text, which dropped the padding). `include_nulls` adds NULL rows only for `equal`, `not_equal`, `in`, `not_in` (it made `is_not_null` always true). A string operator on a non-text column compiles to `FALSE` (the application layer raises there). Values are typed by the same code. A rule whose `join_type` is `filter` is no longer skipped. **Run `rake permission_forge:rls:sync` after upgrading** (`GENERATOR_VERSION` 3; `rls:status` reports every protected table as stale until then, and the old policies stay in force meanwhile — wider than the application layer in the cases above).
- **A user object read on several threads at once could be left with an empty permission hash.** A read-through rebuild handed its hash back to `permissions_hash` through instance variables of the user, which every rebuild cleared when it finished. When two threads missed the cache on the same user object at once (a user handed to threads of a request, or kept across requests), one of them could get `{}` and memoize it until the next invalidation in the process: every `can_*?` check denied, every field hidden under the default `unconfigured_field_strategy = :block` (passed in the clear under `:warn` or `:pass_through`), and row-level rules switched off for that object, because an empty hash has no `permission_set_rules`. Each rebuild now hands its hash back on its own thread, and a host override of `regenerate_permissions` whose `super` runs on another thread or fiber gets the hash `super` memoized. The `{}` a build is answered when it asks for its own user's permissions (a masked attribute read by the profile builder) used to be memoized as well, so another thread reading that object during the build was served it; it is now returned to that call alone and never memoized. A host override of `regenerate_permissions` that returns without building the hash for the cache key — it skips `super`, or runs it where the tenant is another — used to leave `{}` on every call (row-level rules off); it now raises `PermissionForge::ConfigurationError` naming the key. A user object loaded per request on one thread was not affected.
- **A user object read on several threads at once could keep another tenant's hash, or a hash read from the store before an invalidation.** The memoized hash was stored as four instance variables (key, version, transaction, hash) written one after the other, so two threads memoizing on the same object could leave one thread's key with the other thread's hash — another tenant's permissions under this tenant's key — or a hash read before an invalidation under the version after it. The memo is now one frozen object written in one assignment, and a hash read from the cache store is memoized under the version from before the read, so an invalidation during the read retires it. A hash built inside a transaction whose hashes are withheld (`config.snapshot_transactions`) is served only on that transaction's connection: another thread's connection does not see the rows it was built from (`OpenTransaction#visible?`), and a thread on another connection neither replaces it nor stays away from the store because of it. The transaction the user object is tied to now lives in the memo too. Objects kept on a user still survive `Marshal.dump`.
- **Reading a record while `MaskedAttributes` was being applied to its class could raise.** When the concern was included at runtime (the engine applies it when a model's first `Resource` row appears) while other threads read records of that model, `read_attribute`, `[]`, `attributes`, `as_json` and `to_json` could raise `NoMethodError` (`pf_resource_symbol`) for an instant, and `as_json(methods: [...])` `NameError` (`guarded_user`). Every read during the include now answers either as without the concern or as with it; no step returns nil, or a stored value once the guard is in place.

### Added

- **Audit event log.** Every create, update and destroy of a Permission Set, Resource, field, action, rule, group, assignment or group membership is recorded in the new `audit_events` table — who did it (`actor_type/id/label`), from where, when, the changed attributes with their previous values or a full snapshot of a deleted row, the Permission Set and person concerned, and one `correlation_id` per transaction — inside the change's own transaction: a change made through the models whose event cannot be written (writes that skip callbacks are never recorded) raises `PermissionForge::Audit::EventNotRecordedError` and rolls back, also when the error is rescued inside an enclosing transaction (`config.audit_change_failure_strategy`). Events are insert-only in Ruby only (`update_all`, `delete_all`, `insert_all` and database access still reach the table; protect it at database level), tenant-scoped, published as `"<event>.permission_forge"` notifications after the commit, and switched by `config.audit_events` (`:auto`: on when the table exists; a boot warning says when it is missing). New: `PermissionForge::Audit.record/instrument/instrument?/correlate`, `PermissionForge.with_audit_actor`, `record.audit_as`, `Audit::Context`, `Audit::EventCatalog` (adding an event is one entry), `Concerns::RecordsAuditEvents`, `OpenTransaction#before_commit` and `#after_end`, and the options `audit_events`, `audit_actor_resolver`, `audit_request_context`, `audit_change_failure_strategy`, `audit_hook_failure_strategy`, `audit_runtime_events`, `audit_log_subscriber`, `audit_retention_period`, `audit_log_authorization` and `admin_assignment_authorization`. Run `bin/rails generate permission_forge:upgrade` and migrate; the migration (`--tenant-column`, irreversible) also adds the assignment-review and acknowledgement columns. See `docs/audit-log.md`, which also lists what is not recorded.
- **Who did it, in every request.** The admin UI and the API record the acting person on every audit event — `config.audit_actor_resolver`, else the signed-in user, else the HTTP Basic username (`actor_type: basic_auth`) or an anonymous API client — with the request id, IP (`config.audit_request_context`; client-influenced, correct only with trusted proxies configured), an optional `reason` parameter and one correlation id per change request; jobs are recorded with source `job`. Failed Basic and API sign-ins, refused API authorizations and locked-record refusals are recorded (`admin.auth_failed`, `api.auth_failed`, `admin.lock_refused`) even when the surrounding transaction rolls back (not inside a non-joinable one), and viewing someone's effective access, the audit tabs and CSV exports are recorded (`admin.effective_access_viewed`, `audit.viewed`, `audit.exported`). Event columns are cleaned once (valid UTF-8, one line, no control characters, at most 255 characters). Refusals of `admin_assignment_authorization` and `audit_log_authorization` are recorded, and so are reads of the audit log through the API. `created_by` / `updated_by` are only stamped for a record of `audit_user_class`.
- **Audit events cover copies and cascades.** Duplicating a Permission Set or group (admin UI, "start from", API clone) credits the person making the copy on every copied row (fresh uuid, `created_by`/`updated_by` reset) and records `permission_set.cloned` / `permission_set_group.cloned` with the source; copies are created unlocked instead of unlocked afterwards with `update_all`; deleting a group detaches its Permission Sets through audited saves (one `permission_set.updated` each) instead of `dependent: :nullify`; Review-and-save and field sync run all-or-nothing under one correlation id, and a Review-and-save that fails halfway leaves neither changes nor events, even inside a caller's transaction; field generation (`Resource.grant_full_access!`, API `generate_fields`) is all or nothing under one correlation id; a copied field starts without the original's "This is intended" acknowledgement.
- **Access review and assignment evidence.** "Keep" records `reviewed_at` and `reviewed_by_id` with an `assignment.reviewed` event (decision `keep`). "This is intended" records `sensitive_acknowledged_by_id` with a `field.sensitive_acknowledged` event. Every grant, expiry change, revocation and group membership change from the admin UI and the API writes its event with actor, person, expiry and reason, and the reason is also kept on the row. New `config.admin_assignment_authorization = ->(controller, target, user_ids, action)` is asked before each of them (`:grant :revoke :change_expiry :review :add_member :remove_member`), for example to forbid self-assignment; consent withdrawal, erasure, the expired-assignment clean-up, assignments removed with a deleted Permission Set or group, and Ruby/console calls are not gated by it. `record.audit_as` only renames a model's own update events to the names listed in `RecordsAuditEvents::AUDIT_AS_RENAMES`.
- **Audit trail for housekeeping, and retention.** `DataSubjectErasure`, `ConsentWithdrawalHandler` and `ExpiredAssignmentCleaner` take `actor:` and `reason:` and write one summary event (`erasure.performed`, `consent.withdrawn`, `cleanup.expired_assignments`) next to the per-row revocations; erasure also clears the person's name from existing events in every tenant (ids stay). New `Services::AuditEventPurger` and `rake permission_forge:audit_events:purge` (`DRY_RUN=1`, `ACTOR=`) delete events older than `audit_retention_period` in batches, each batch with its own `audit.purged` event in one transaction (a batch whose event cannot be written is not deleted; `audit.purged` events are never purged; no route or API reaches the purge). Rake tasks take `ACTOR=`/`REASON=`; report tasks record `report.generated`.
- **Runtime decision events.** Row denials and nil-user denials (`access.denied`), refused controller actions (`action.denied`), every way past the row-level rules (`rule.bypassed`: view_all, modify_all, nil_user, scope_suspended, auto_scope_opt_out, no_rules, guard_bypass — once per request under auto-scoping), Level 2 findings (`query.unscoped`), field reads (`field.access`, one per record read, listing hidden and masked field names, never values), dropped params (`params.filtered`), refused masked write-backs (`write.masked_skipped`) and permission hash rebuilds/invalidations are published as `"<event>.permission_forge"` notifications; denials are stored by default, the other groups per `config.audit_runtime_events` (`denied bypass field_read params_filtered cache`). Denials inside a transaction that rolls back are still recorded. `NotAuthorizedError` gains `#user`, `#record`, `#record_id`; `ActionNotAuthorizedError` gains `#user`, `#record`. `config.audit_log_subscriber = true` writes one JSON line per event (name labels left out, event `data` included). With nobody listening, attribute reads are not slower than before (measured against the previous commit in `docs/benchmarks.md`, "Audit events: attribute reads").
- **Audit log in the admin.** A new Audit log page lists every recorded event with filters (dates in the application's time zone, event, category, actor, person, Permission Set, action), page links and no cap, opens each event with who/where/why and its before and after, and exports the current filter as CSV or JSON with every column and a metadata block (exported at, time zone, by, filters, row count), CSV-injection safe and streamed in batches. The Permission Set and person audit tabs show real timelines; a "Who holds what" export lists every assignment with who granted it, its expiry and last review; review labels read "Reviewed by … on …" or "Never reviewed"; "Last edited by" comes from the latest change event; change forms take an optional reason; views of the log are hidden from lists unless asked for and always exported; Home warns when the audit log is not recording. The log, its exports, "Who holds what" and the audit tabs and CSVs are gated by `config.audit_log_authorization` (refusals recorded as `admin.auth_failed`, views and exports as `audit.viewed` / `audit.exported`); the "Last edited by" footer and the "Assigned by" labels are not. Settings: "Record who created and last edited".
- **Read-only audit API.** `GET /api/audit_events` and `/api/audit_events/:identifier` with filters (time range, event, category, actor, subject, Permission Set, record, correlation id), pagination, `config.audit_log_authorization` enforced through `Audit::LogAccess`. A `page` beyond 2,147,483,647 is clamped on every paginated API endpoint.
- **Security audit: audit-log check.** `rake permission_forge:audit` gains the `audit_trail` check (table missing, audit off, shared login, anonymous API client, unknown actors, self-granted access, runtime groups, failure strategies, retention). Boot warns for audit off and for a shared login; `audit.settings_observed` records audit-setting changes at boot (a toggle made at run time after boot is not observed).
- **Documentation:** `docs/audit-log.md` (what is recorded and what is not, configuration, failure strategies, exports, retention, protecting the table at database level, forwarding, clock synchronisation and the other host duties).
- **Controller actions as permissions.** Include `PermissionForge::Concerns::ControllerActionGuard` in a controller and its actions are checked against the current user's Permission Sets before they run: REST actions against the Resource's CRUD flags, other actions against the Resource's custom actions (`user.can?(:export, :Customer)`). A denied request raises `PermissionForge::ActionNotAuthorizedError` (with `resource`, `action`, `controller_path`, `reason`) — the guard never renders. Actions map to a Resource by convention (`customers` → `Customer`), by `permission_forge_actions resource:, actions:, rest_actions:` on the controller, or by `config.controller_action_resolver`. `ControllerActions::Authorizer.allowed?` answers the same question for hiding buttons. See `docs/controller-actions.md`.
- **Managed actions.** An action is *managed* once an active row for it exists in any active Permission Set; from then on only people whose sets permit it can run it. An action or Resource nobody manages follows `config.unconfigured_action_strategy` (`:allow` by default, or `:block`). `config.action_guard_bypass` skips the guard for chosen people; with no current user the guard follows `nil_user_strategy`.
- **Admin: controller actions on the Actions tab** (`config.controller_action_discovery = true`). Lists the app's controller actions that map to the Resource, with their endpoints, whether the controller includes the guard, and what applies right now. Discovered actions are added per row or in bulk through *Review and save*, which states when adding makes an action managed for everyone. With discovery off the tab is unchanged.
- **Virtual fields are first-class in the admin.** *Add a resource* presets and *Sync with model* now create rows for a model's declared virtual fields, and an unconfigured virtual row says what applies to it right now.
- `config.extra_fields_default_access` — `:grant` (default, as before) or `:unconfigured`: a declared virtual field with no row gets no implicit access and follows `unconfigured_field_strategy`.
- `config.virtual_field_discovery` — the admin also lists attribute-API attributes and store accessors as virtual fields. Discovered names never get implicit access.
- `config.mask_virtual_attributes` (`false` / `:auto` / list of models) — model-level masking of virtual reader methods on top of column masking: a Hidden or Masked virtual field is hidden or masked when code calls the reader, including `as_json(methods:)`. `record.pf_without_virtual_masking { ... }` reads the real value inside the model. See `docs/masked-attributes.md`.
- Audits cover virtual fields: `GdprFieldAuditor` (new `:implicit_virtual_grant` finding), `MaskedAttributes.explain_all`, `rake permission_forge:audit` (`implicit_virtual_personal_data`).
- `rake permission_forge:audit` has a new `action` check: managed actions nobody is granted, managed actions with an endpoint on a controller that does not run the guard, action rows no controller action maps to, rows whose name is not a valid action key, and discovery without any guarded controller.
- `config.snapshot_transactions` (`:auto`, `true`, `false`) — whether a transaction is treated as reading from a snapshot. `:auto` decides from the adapter and the isolation level Rails opened the transaction with, without asking the server; set `true` for a PostgreSQL whose default isolation level was raised for the database or role, `false` for a MySQL at READ COMMITTED. Any other value raises `ConfigurationError`.
- `config.on_cache_failure` and the `cache_failure.permission_forge` notification (`operation:`, `user_id:`, `keys:`, `error:`).
- `User#invalidate_permissions` returns whether the cache store confirmed it. `PermissionForge::Cache::Failure.none? { … }` says the same for a block of code, whatever a host's override of that method returns; the services and admin screens use it: `DataSubjectErasure` (`cache_cleared`; `nil` when called inside a transaction, where it is only known at the commit), `ConsentWithdrawalHandler` (`invalidated`), the `invalidated` count of `BulkPermissionSetAssignment` and `ExpiredAssignmentCleaner`, and the People screens' "refresh cached permissions", "erase", "withdraw consent" and "remove all", which show an error when the store did not confirm. It sees failures reported during the block on the calling fiber: one reported later, by an `after_commit` of a transaction the host opened around the call, is not seen (it still reaches `on_cache_failure`).
- `PermissionForge::OpenTransaction.withholding` — for a host that writes a cache entry of its own derived from the permissions (a `regenerate_permissions` override): non-nil when the hash just built must not be shared.
- `PermissionForge::Cache::Base#expunge(key)` — remove a key and say whether it is certainly gone (custom backends inherit a default built on `delete`).
- `rake permission_forge:audit` lists rules in effect that match nothing because their value is not one their column can hold, or their field name is not a name (`unusable_rule_values`; medium when people hold the set, otherwise low). Run it after upgrading.
- The suite runs on MySQL: `DB=mysql BUNDLE_GEMFILE=gemfiles/mysql.gemfile bundle exec rake test` (trilogy; `MYSQL_HOST`, `MYSQL_PORT`, `MYSQL_USER`, `MYSQL_PASSWORD`).
- Install generator options `--user-id-type` and `--tenant-id-type` (`bigint`, `integer`, `uuid`, `string`), detected from the configured user model and the `--tenant` model when not given.
- `PermissionForge::Services::HostKeyGuard` — reading permissions or writing an assignment raises `ConfigurationError` when an integer column would have to hold a non-integer host key. It checks `user_id` and every tenant column, including the audit log's once `audit_events` exists (a truncated tenant id would show one tenant another's events). Checked at the point of use, not at boot, so `db:migrate` can still run.
- A fresh-install test: a child process boots a brand-new Rails app, runs the real install generator with default flags, the generated initializer and migration, and exercises the core contract on the stock `rails new` test settings (default prefix, `:null_store`), for integer and string user keys.

### Changed

- **The "who holds what" export is streamed.** Assignments were all read into memory before the first byte was sent; they are now read in batches of 500 while the file is written, as the audit log export does. Output is the same. `row_count` is the count when the export starts: an assignment removed while the file is written is missing from it. The streamed body of both exports now runs with the action's tenant and with record rules suspended, as the action did (a host that set the tenant in its own `around_action` made the body raise or read the wrong tenant, and a record rule on the user model blanked the person columns).
- **Audit closing fixes.**
  - The association writers Rails generates for the gem's collections (`user.permission_sets.delete`, `set.user_ids = []`, `group.permission_sets = []`, `clear`, …) remove assignments, memberships and set links through callbacks: an event and a cache invalidation each. `clear` and `delete_all` without an argument now run record by record; an explicit `delete_all(:delete_all)` or a narrowed relation is still plain SQL and not recorded.
  - Consent withdrawal is one transaction with its revocations and its `consent.withdrawn` summary.
  - `field.access` names the fields read in the clear (`passed_fields`); a hidden virtual reader dropped from `as_json(methods:)` is listed; `record.attributes` with no user publishes the bypassed decisions and calls `on_field_filtered`.
  - Audit sentences name sets, groups and people as they were at the event, and say when a revocation removed an expired assignment (the clean-up's reason defaults to `expired`).
  - Every form that changes permission data takes an optional reason.
  - New security finding `audit_anonymous_api`; `audit_unknown_actors` counts change events only; the other audit-trail findings say more precisely what is at risk.
  - `audit_events = true` without the table is shown as a risk in Settings, Home and the log.
  - The set and person CSVs are `no-store`, and `/permission_sets/:id.csv` no longer fails without `?tab=audit`.
  - The upgrade's de-dup migration prints what it deleted.
- **Upgrading: the audit log.** Run `bin/rails generate permission_forge:upgrade --skip` (adds the migrations you do not have yet and leaves earlier ones alone; `--tenant-column=<column>` for tenant-scoped installs; a fresh `install` takes `--tenant=Model`) and `bin/rails db:migrate`; the upgrade also runs on installs that already have the resource-field unique index (every install from 0.11 on); the migration is irreversible and leaves existing assignments with no `reviewed_at`. Set `config.audit_actor_resolver` so events name a person. `rake permission_forge:audit` with `FAIL_ON=high` now also fails on an app that has not run the migration (`audit_table_missing`), on `audit_events = false` and on self-granted access; `FAIL_ON=medium` or `low` also on a default HTTP Basic install, and on an install with the API enabled (`audit_anonymous_api`), until `audit_actor_resolver` is set, on `unknown`-actor change events in the last 30 days and on `audit_change_failure_strategy` other than `:raise`; `FAIL_ON=low` also on `audit_hook_failure_strategy = :log`. See `docs/migration-guide.md`.
- **Staleness is measured from the last review.** An assignment is stale when it is permanent and its `reviewed_at` (else `created_at`) is older than `admin_stale_assignment_days`; editing an assignment is no longer a review, and existing rows are not backfilled. `StaleAssignmentAuditor` rows gain `last_reviewed_at` and `reviewed_by_id` and count `days_stale` from the review; `rake permission_forge:stale_assignments` prints days since the last review or grant.
- **A change fails when its audit event cannot be written** (`audit_change_failure_strategy = :raise`, the default); so does a view or export of the audit log. Choose `:report` or `:log` to let changes through; the security audit then reports `audit_changes_unrecorded`.
- **`config.audit_runtime_events` is stored frozen**: `config.audit_runtime_events << :bypass` raises; assign an array.
- **`on_rule_bypass` and `on_field_filtered` are subscribers of the new events.** Same signatures; their errors are no longer swallowed but follow `config.audit_hook_failure_strategy` (default `:report`: logged and handed to `Rails.error`; `:raise` lets the error replace the decision's outcome); `on_field_filtered` is called once per field decision, in the same order with the same arguments: as the decision is made when it is the only listener and `field_read` is not stored (as before), otherwise when the read returns.
- **The per-person and per-Permission-Set CSV exports (the records a person created or last edited) are no longer capped at 500 rows per type.**
- With defaults unchanged, apps whose models declare sensitive-looking virtual fields without rows will see them in the Home privacy audit, in *Sync with model* ("N new"), and in `rake permission_forge:audit`. **`rake permission_forge:audit_masks` now exits 1 for them** — give the fields a row or set `extra_fields_default_access = :unconfigured`.
- `ResourceFieldGenerator` also creates rows for declared virtual fields when `extra_fields_default_access = :unconfigured`.
- **The JSON API rejects action names that are not valid keys** (lowercase letters, digits and `_`, starting with a letter, up to 63 characters) with a 422 on create and on rename — the rule the admin screens already applied. Existing rows are untouched and can still be updated, cloned, or renamed to a valid key.
- **Cache invalidation is coalesced per transaction.** Each permission record used to invalidate every affected person's cached hash in its own `after_commit` — once per record, per person. The records written in one transaction now share an invalidation batch: each person (per tenant) is invalidated once per commit, and the affected-user lookup is not repeated for records of the same Permission Set. Saving 20 records in a set assigned to 50 people goes from 1,000 `invalidate_permissions` calls and about 1,120 SQL statements to 50 calls and about 65 statements. `User#invalidate_permissions` is still the method called, once per person. The three callbacks `:invalidate_permissions_for_users`, `:invalidate_managed_actions` and `:invalidate_user_permissions` are now one `after_commit :invalidate_after_commit`; a host `skip_callback` on the old names raises. Writes that skip callbacks (`update_all`, `insert_all`) still need a manual `invalidate_permissions`, as before.
- Moving a `Resource` (or a field, action or rule) to another Permission Set also invalidates the people of the set it left.
- `FieldPermissionMerger` merges field rows only; the implicit entries for extra fields come from `Services::ExtraFieldDefaults` (called by `PermissionHashBuilder`). Code calling the merger directly no longer gets them.
- Locale keys `resource_actions.show.{permitted,not_permitted,blocked,unchanged}` moved to `resource_actions.states.*`. Host overrides of the old keys need renaming.
- `ResourceActionsController::KEY_FORMAT` moved to `PermissionForge::ControllerActions::KEY_FORMAT`.
- **Reading a column that was not loaded raises on a model with `MaskedAttributes`, as it does on any model.** On a record loaded with a partial `select` (`Customer.select(:id)`), a masked getter, `email?`, `slice`, `as_json(methods:)` and `read_attribute_for_serialization` returned `nil` or `false` where Rails raises `ActiveModel::MissingAttributeError`; they now raise. Code that leaned on that `nil` must select the column or rescue.
- `record[:id_value]` and `read_attribute(:id_value)` return the id on a model with `MaskedAttributes` (Rails' own alias of `id`); for a user under `:block` they returned the hidden value.
- Every class that declares an `alias_attribute` in or above a model with `MaskedAttributes` gets a `MaskedAliasAccessors` module in front of its generated attribute methods, including a parent or abstract base that does not have the concern. Records of classes without the concern behave as before; `instance_method(:alias).owner` is that module. On Rails 7.1 the deprecation "model aliases `x` and has a method called `x` defined" is no longer printed for such classes.
- After a rebuild the user object keeps the hash it built; it is not read back from the store (a rebuild is 3 store reads and 1 write, was 4 and 1). One invalidation is 2 writes and 2 deletes for a cached user and 3 writes and 2 deletes for an uncached one (was 1 write and 2 deletes): a delete that answers "nothing there" is followed by a one-second placeholder write, which is what tells an absent entry from a store that is down.
- `ControllerActions::ManagedIndex.invalidate!` checks the store's answers, tries every key, reports a removal it could not confirm, returns whether all were confirmed, and no longer raises.
- `PermissionForge.cache.clear` removes nothing on Solid Cache and Memcached (no `delete_matched`); the log message and docs now say so and name the alternatives (`docs/configuration.md`, "Cache Consistency").
- With Solid Cache on the application's own database connection (not a separate cache database), an `invalidate_permissions` inside a transaction holds a row until the commit, so another request of that user — or an admin's invalidation of them — waits for it.
- **Upgrading: rule values.** Rules are rows somebody typed, so check them with `rake permission_forge:audit` (`unusable_rule_values`).
  - *Newly matches.* PostgreSQL (these raised): a decimal, a number past the column's range or scientific notation on an integer column; an integer-backed enum label; `current_user` on a string column. SQLite: boolean words other than `1`/`0`; enum labels; `T`-notation date-times; time columns; `%`, `_`, `\` in string operators.
  - *Newly matches nothing, everywhere.* Text that is not a number or one of the boolean words `true t yes y on 1` / `false f no n off 0` (PostgreSQL also read prefixes such as `tr`); `0x1F`, `1_000`, `NaN`, `Infinity` and numbers past double range; an unknown enum label; `current_user` on a boolean or date column, or inside a list or range on a number column; `not_in` with an empty list; `between` without exactly two values; a field name with an empty part (`owner_id.`), which is also rejected on new rules and renames. On MySQL and SQLite only: a date or time that is not ISO 8601 — PostgreSQL still reads its own notations (`today`, `10.01.2026`) and raises on the rest, as before.
  - *Returns other rows.* MySQL: `true`/`yes`/`on` matched the FALSE rows; an enum label matched the stored-0 rows; `current_user` on a string column compared numerically; decimal `in`/`not_in` compared as floats; a `tinyint(1)` column holding other numbers only matches boolean words. All databases: a string-backed enum label now means its stored value (when a label equals another label's stored value, the label wins); a date-time offset is applied (PostgreSQL ignored it on `timestamp without time zone`; MySQL used the session zone); `between '5,50'` on a string column is a text range. MySQL and SQLite: a date column compared with a date-time value compares the day.
  - *Host operator strategies.* One registered under a built-in operator name receives Integer / BigDecimal / true / false / Date / Time / String, and an Array for `in`, `not_in`, `between`; it is not called when the value is unusable. A strategy under a name of its own gets the value as written (`current_user` replaced by the id).
  - *RLS.* A rule with an unusable value now syncs (as `FALSE`) instead of failing the sync. A date PostgreSQL cannot read still fails the sync at that table and leaves the tables after it as they were. A word like `today` in a policy is read when the policy is created, not per query. `RlsOperatorSql` strategies and helpers take the typed value.

### Fixed

- **The default install works.** The install migration prefixed foreign-key *columns* as well as tables (`permission_forge_permission_set_id`), while the models read `permission_set_id`, so an install with any non-empty table prefix — including the default — could not create or read permission data. Columns are never prefixed now; only table names and `to_table` are. Unprefixed installs generate the same migration as before. The `permission_forge:upgrade` de-duplication migration had the same mistake and is fixed too. `docs/table-prefix.md` has the column renames for a prefixed install made with 0.12.2 or earlier.
- **A cache that drops writes no longer switches row-level rules off.** After a rebuild the read-through re-read the store and fell back to `{}`. With `cache_backend = :null`, a `NullStore` behind `Rails.cache` (the stock Rails test environment) or a store outage, every `can_*?` was false but `permission_set_rules` was empty too, so `find_by`, `permission_scoped` and auto query scoping applied no rules. The freshly built hash is returned instead; `{}` remains only for the re-entrancy guard.
- **UUID and string keys no longer merge users.** `user_id`, `created_by_id` / `updated_by_id` and the `--tenant` column were always `bigint`; a UUID was stored as its leading digits with no error, so a user who was never assigned inherited the sets of any user sharing those digits (and UUID-keyed tenants would have shared permission data the same way). The install generator now types these columns from the user and tenant models' primary keys — the audit log's `reviewed_by_id`, `sensitive_acknowledged_by_id` and tenant column included (the upgrade copies the types of your existing columns) — and `BulkPermissionSetAssignment` no longer calls `to_i` on ids.
- **API `generate_fields` is authorized and honours locks.** `POST .../resources/:id/generate_fields` skipped `api_action_authorization`, `api_require_authorization` and the `is_editable` lock, so a caller the hooks would deny could grant read and edit on every unconfigured column. It now passes the hook (action `:generate_fields`) and returns 403 when the resource or its permission set is locked.
- **An edit by nobody, a Basic-auth login or an API client no longer blanks `updated_by_id`**; the previous editor is kept; `created_by_id` is stamped on create and `updated_by_id` on create and on each update, only from an actor that is a record of `audit_user_class`. The admin's "Last edited by" comes from the latest change event, because the row can pair a kept editor with a newer `updated_at`.
- **A switched-off field row is described as what it is.** The engine skips a row with `is_active: false`, so the field behaves as if that set had no row for it. The Home privacy card now says its setting is *turned off* (it said "Not configured"), the "in other sets" list of the field drawer and Field lookup marks a row that is not in effect — the row, its resource or its Permission Set is off — with an Off badge instead of showing its level as if in force, and the card notes that each line looks at one Permission Set on its own.
- **`GdprFieldAuditor` reads only rows in effect** (active row, active resource, active granting Permission Set — `ResourceField.in_effect`). A switched-off unmasked row was reported as `:unmasked_field` although masking it would do nothing, and a column whose only row was switched off, or sat in a switched-off resource, a switched-off set or a muting set, counted as mapped. Such a column is now reported once, as `:unmapped_column`. **`rake permission_forge:audit_masks` can newly exit 1, and `rake permission_forge:audit` can newly report a high finding** (under `unconfigured_field_strategy` `pass_through` / `warn`) for these columns; rows that are not in effect no longer produce `:unmasked_field` or `:cross_set_unmasking` findings.
- **Admin: the Fields tab's bulk "Set to" buttons did nothing with JavaScript on.** The script that opens *Review and save* in a dialog posted the form without the pressed button, so the chosen level was lost and the page answered "No changes to save". It now sends the button. Related fixes in the same script:
  - "Select all shown fields" no longer ticks rows hidden by the search box, and a row that is filtered out leaves the selection.
  - *Discard* also clears the bulk selection bar.
  - Going *Back* from the review dialog keeps the leave-page warning armed.
  - If the script's request fails, the retry is made by pressing the same button again, so it keeps the button's value and target (a failed "Check names" preview could fall back to posting the real assignment).
- **Admin: Enter in a text box no longer triggers the wrong button.** On the Resource page it submitted through the first bulk "Set to" button, proposing that level for the ticked rows; in the field drawer it submitted through "Apply recommendation" (changing the level at once and dropping the typed label) or "Explain". Both forms now have a plain default button, so Enter means review, or save.
- **Store accessors on a hidden or masked store column no longer crash or wipe the stored data.** Rails reads and writes a store (`store :settings, accessors: [...]`, `store_accessor`) through the column's getter, which `MaskedAttributes` masks. With the column hidden or masked for the current user, Rails saw `nil` where it expects the hash: on Rails 7.1–8.0 reading a key raised `NoMethodError`, and on every version Rails replaced the column with an empty hash in memory, so a later `save` wiped the stored data. Reading a key now returns the hidden value without touching the column, and writing a key works on the stored hash, so the other keys survive.
- Admin copy: the Albanian and Macedonian strings added in this release now use the same words as the rest of each file ("kontrollues", "e ndryshueshme", "картичка", "ја следи поставката …"), and the "add discovered actions" label carries its count in the singular form too — Macedonian uses the singular for 21, 31, 101.
- Admin: the default buttons added above stay rendered (clipped out of sight, out of the tab order) instead of `hidden` — Safari before 16.4 ignores a `display:none` button when Enter looks for a form's default button. The rule builder gets the same default button (Enter in the Name box re-rendered the builder and saved nothing), and a drawer opening moves focus to its first real control again. Verified in Firefox 155, WebKit 26.6 and Chromium 153, with and without JavaScript.
- **A resource can no longer get a second action row with the same name.** Two rows for one action are OR-ed when permissions are built, so a second row could permit what the first one blocks. Through the JSON API a duplicate raised `ActiveRecord::RecordNotUnique` (a 500) on tables that have the unique index and was accepted on tables that do not; it is now a 422 with the engine's translated message, on create, on rename and when a row is moved to another resource. Rows that already share a name stay editable: `rake permission_forge:audit` lists them (`duplicate_actions`, medium), and cloning a Permission Set copies them as the single row they amount to.
- **`rake permission_forge:audit_masks` prints every finding it counts.** The header counted five kinds of finding and only three had a line. View All on a resource with sensitive fields now prints as `[VIEW ALL]`, a field unmasked in one Permission Set and masked in another as `[OVERRIDES MASK]`; the three existing lines, the all-clear line and the exit status are unchanged (`GdprFieldAuditor::TextReport`). Both checks are also more exact, in `GdprFieldAuditor` and so in the `personal_data` check of `rake permission_forge:audit`: View All is reported only for a resource in effect in a granting set (it was also reported for a muting set, where `view_all` takes the bypass away, and for switched-off rows), and cross-set unmasking only when the same field of the same resource is masked in another granting set (it matched on the field name alone, across resources and inside a single set). **`audit_masks` can newly exit 0** where those were the only findings.
- `ResourceField` name uniqueness is checked the way the column's collation compares. The forced case-sensitive check let `Email` through beside `email` on MySQL's default (case-insensitive) collation, and the unique index then raised `ActiveRecord::RecordNotUnique`; it is now a validation error there. Nothing changes on PostgreSQL and SQLite, where the two stay separate fields.
- **A store accessor on a partially loaded record could wipe the stored hash.** On a record loaded without its store column, reading a store key and saving nulled the column, and writing a key replaced the whole hash, on a model with `MaskedAttributes`. The accessor is now left to Rails, which raises `ActiveModel::MissingAttributeError`; the stored hash is untouched.
- `RlsPolicyGenerator#digest` raised `ArgumentError` for two rules of one set that differ only in `include_nulls`.
- `DB=postgres bundle exec rake test` failed five `RlsEnforcementTest` cases that pass under `rake test:rls`: other test files define more protected models on the `customers` table, and the last one synced replaced `Customer`'s policies. The test now narrows the protected models to `Customer`. (The cause is a limit of its own: two protected models on one table share one set of policies.)

### Upgrade notes

- An `api_action_authorization` lambda that switches on the action name must handle `:generate_fields`; anything it does not allow is now denied.
- Hosts with UUID or string user keys on a schema created by 0.12.2 or earlier get `ConfigurationError` on the first permission check. See "UUID or string keys" in `docs/migration-guide.md`.


## [0.12.2] - 2026-10-04

### Fixed

- **`config.tenant_column` is now honoured.** It was never passed to `acts_as_tenant`, so a custom column scoped queries on the inferred `<model>_id` column while cache invalidation read the configured one. `HasTenantScoping` now declares the association with `foreign_key: config.resolved_tenant_column` and `class_name: config.tenant_model`.
- **Namespaced tenant models** (`config.tenant_model = 'Billing::Account'`, `--tenant=Billing::Account`) produced an invalid association name and a `billing/account_id` column. Both now use the demodulized name (`:account`, `account_id`).
- **Boot now fails when `tenant_model` is set but the `acts_as_tenant` gem is not loaded** (`PermissionForge::ConfigurationError`). Previously the tenant scope was silently skipped and every tenant's permission data was visible to every other tenant.
- `apply_tenant_scoping!` is idempotent — a second application no longer adds a second tenant default scope.
- Configuration docs claimed rows with a NULL tenant column were visible to all tenants; acts_as_tenant hides them under every tenant. The comment and `docs/multi-tenancy.md` now say so, and document the tenant-less (job/console) behaviour.

### Added

- The install migration indexes the tenant column on all 8 tables, and `rails generate permission_forge:install --tenant=Account` writes `config.tenant_model = 'Account'` into the generated initializer.
- Tenancy test suite (`test/permission_forge/tenancy/`): row isolation across all 8 models, per-tenant cache invalidation including changes made with no tenant set, `PermissionScopedFindable` on a tenant-scoped host model in both declaration orders, API and admin UI isolation, and the configuration/generator surface.

## [0.12.1] - 2026-10-03

### Added

- **`rake permission_forge:audit`** — a read-only security review, safe to run in production (`kamal app exec -i "bin/rails permission_forge:audit"`). Reports findings from Critical to Info across configuration (admin UI with no authentication, process-local cache in production, fail-open flags, unguarded API mutations), privileged access (View All / Modify All, temporary-looking sets, broad delete), assignments (stale, deleted or deactivated users, expired rows, people with 3+ sets), record rules, data integrity (duplicate field rows, dependency violations, unknown models) and personal data. `FORMAT=json` for machine output, `FAIL_ON=high` to fail CI. In code: `PermissionForge::Services::SecurityAudit.call`. See `docs/security-audit.md`.
- **Admin Home: "Record rules not applied everywhere"** — lists active rules the app's query scoping won't apply to every query (all of them while `auto_query_scoping` is off; join rules when it's on). The Rules tab shows the same warning as a banner.
- `PermissionSetRule#join_rule?` / `.join_type_rules` and `Resource#rules_bypassed?`.

### Fixed

- **`permission_forge:upgrade` now uses the app's table prefix.** It defaulted to `permission_forge_`, so apps on another prefix (e.g. `""`) got migrations for tables that don't exist unless they passed `--table-prefix`. The default is now the configured `config.table_name_prefix`; the flag still overrides it. If you generated with the wrong prefix, delete the unapplied migration files and run the generator again.
- The Rules tab's empty state said nobody with the set sees any records. No rules means records aren't limited; it now says so.
- The admin classified rules with a join type but no relationship path as filter rules, while auto-scoping skips them. Both now decide by `join_type`.

## [0.12.0] - 2026-10-03

### Admin UI — redesigned

The built-in admin is rebuilt around the owner's questions ("who can see and do what, and why?"). **The HTML routes changed** (the JSON API is untouched); see `docs/admin-ui.md`.

- **New information architecture:** Home · People · Permission Sets · Permission Set Groups · Settings. Resources are edited *inside* their Permission Set (the old top-level Resources list, which showed the same model once per set, is gone).
- **Home — Needs attention:** privacy audit (sensitive fields shown unmasked, sensitive columns not configured while `unconfigured_field_strategy` lets them through) with *Fix* and *This is intended*; access ending this week (*Extend 30 days*); expired-assignment cleanup with a dry run; stale assignments (*Keep* / *Remove*; staleness measured like `StaleAssignmentAuditor`); sets to tidy up. All-good and first-run states.
- **People and Person:** search and filters; per-person *Access* (end dates, keep, remove, undo), **Effective access** with provenance (which set granted or muted every flag, field, action and record rule) via `PermissionForge::Admin::EffectiveAccess`, parity-tested against `PermissionHashBuilder`; *Audit* (access received, changes made, CSV export). Person actions: remove all access, withdraw consent (dry run), GDPR Art. 17 erasure (dry run + typed confirmation), refresh cached permissions.
- **Permission Set editor:** granting vs **muting** chosen at creation (and switchable behind an inversion warning); start from a copy; Resources matrix with dependency-aware CRUD cells; batched edits confirmed in **Review and save** (lists every change, cascades and affected people; one transaction); Assignments with bulk assign (paste emails/names) and bulk revoke; Conditions tab (IPv4/IPv6/CIDR validation per line, overnight hours, session flag); Audit tab with filters and CSV; deep **Duplicate** that unlocks the copy.
- **Resource page:** CRUD + View All / Modify All, **Sync fields with model** (new columns, missing columns, ignored columns), Fields with a 4-level control (Hidden / Masked / Read-only / Editable; Unchanged / Force mask / Hide in muting sets), filters, search and bulk edit; **Actions** (previously no HTML UI); Rules.
- **Field drawer:** mask strategy with live preview (real `MaskValue`, custom strategies included), privacy recommendation, linked variants, virtual fields, rules using the field, the field **across all Permission Sets**, *Explain for a person*. **Field lookup** ("Who can see iban?").
- **Rule builder:** sentence-style, with field and relationship pickers from model reflection (no free text), 15 operators in plain words, "the current user", include-empty (only for operators it affects), blocked message, join type under *Advanced*, live preview.
- **Settings (read-only):** every option with plain-language copy, current vs default, risk/secure markers, health summary, the 3-level query-scoping ladder, and a copy-paste "How to change" snippet. Secrets are only shown as set/not set; lambdas only as default/custom/not set.
- **Audit:** created-by / last-edited-by footers on every record; person and set audit tabs; a clearly marked "coming soon" change-timeline preview (needs a future audit-log table).
- **Brand:** new logo, favicon and touch icon in the admin; README header uses the new light/dark logo.

### Admin UI — zero host dependencies

- CSS/JS/brand are served by the engine (`PermissionForge::AssetsController`, fingerprinted, cached forever). The admin no longer registers `permission_forge/application.css` with Sprockets/Propshaft; `app/assets` was removed.
- Everything is namespaced: `pf-*` classes, `data-pf-*` attributes, `pf_*` cookies scoped to the mount path, `pf_*` helpers. No inline scripts, styles or handlers (strict-CSP safe; script tag carries the CSP nonce). Every flow works without JavaScript.
- Light / dark / auto themes; English, Albanian, Macedonian. System font stack only (no third-party fonts).
- Host theming hook: override `permission_forge/shared/_head_extra` to add a stylesheet that re-defines `--pf-*` tokens.

### Added

- `config.admin_model_resolver`, `config.admin_session_flags`, `config.admin_stale_assignment_days`, `config.admin_app_name`, `config.admin_back_url` (the "← Back to <app>" link under the logo), `config.admin_docs_url` (admin UI only).
- People search and bulk name matching also use `firstname`/`lastname`/`username`/`login` columns, and multi-word queries match across split name columns ("ana kras" finds Ana Krasniqi whether the app stores `name` or first/last names). Labels compose `firstname`/`lastname` when there is no `name`.
- `resource_fields.sensitive_acknowledged_at` (nullable) for the privacy audit's *This is intended*. New installs get it; existing installs: `bin/rails generate permission_forge:upgrade && bin/rails db:migrate`. The UI hides the button until the column exists.
- `PermissionForge::Admin::*` read models/services behind the screens: `EffectiveAccess`, `ChangeSet`, `AttentionItems`, `SettingsCatalog`, `ModelCatalog`, `FieldRows`, `RuleForm`, `AuditTrail`, `PeopleDirectory`, `PersonLabel`, `SensitiveColumns`, `ExpiryPresets`, `BulkPeopleMatcher`, `FieldLevel`.
- `docs/configuration.md` gains an *Option reference* with one anchor per option (the Settings page links to them).

### Removed

- Old HTML admin controllers/views (`DashboardController`, top-level `ResourcesController` routes, `PermissionSetUsersController`, the `HtmlCrudActions` concern) and the asset-pipeline stylesheet. Hosts that overrode old engine views should re-check overrides against the new view paths.

### Noted (engine behaviour, unchanged)

- Field `mask_access` is AND-merged across every granting set that configures the field, so a set that lists a field as **Hidden** (read off, mask off) still counts towards *unmasking* it for people who also have a set that reads it masked. The Effective access screen shows the real outcome.
- `user_active_check` is not applied when building permissions (only `PermissionSetUser#deactivated?` uses it).

## [0.11.0] - 2026-07-28

### Performance — fixed

- **`permissions_hash` is now memoized per user instance** (retired by a process-wide version bump on any `invalidate_permissions` / `regenerate_permissions` / cache-store swap, by `#reload`, and by a tenant cache-key change). Previously EVERY call — and MaskedAttributes triggers one per attribute read — paid a full cache-store round-trip plus deserialization of the entire hash; on a host with a multi-MB hash and a store-backed cache this turned an admin show page rendering a user dropdown into a 40-second, GC-thrashing request. The memoized hash is a shared object: **treat it as read-only** and deep-dup before mutating.
- **`pf_raw_user_attribute` now reads real columns via `read_attribute_before_type_cast` FIRST**, falling back to the public reader only for virtual attributes or blank columns. Dropdown labels no longer route through the AttributeAccessGuard per attribute per user, and can no longer show masked/hidden sentinels (the dropdown is documented masking-exempt admin infrastructure). Note: a host method overriding a *populated* column is no longer consulted for labels — use `config.user_label_formatter` for custom label logic.
- **`DataSubjectErasure` invalidates through `invalidate_permissions`** (all cache keys + memo version bump) instead of a raw single-key cache delete, so no live instance can keep serving an erased user's permissions from its memo.

### Added

- **`config.user_list_limit` (default 500)** — hard cap on the admin UI assignment dropdowns, applied after excluding already-assigned users. Without a `user_list_resolver` the dropdown falls back to the host's ENTIRE users table; the cap stops that from rendering six-figure `<option>` lists. A resolver relation carrying its own smaller LIMIT is preserved; `nil` disables. When the cap trims the list the dropdown renders a localized hint (new i18n key `permission_forge.shared.user_select_truncated` in en/sq/mk). **Behavior change for hosts with >500 users and no `user_list_resolver`** — configure a resolver to control which users appear.

- **Three-level configurable query scoping** (all default OFF — zero behavior change unless enabled; see `docs/query-scoping.md`):
  - **Level 1 — ENFORCE (`config.auto_query_scoping = :filter_only`).** A permanent `default_scope` on protected models applies the current user's filter-type rules to every relation (`where`/`all`/`find`/`first`/`count`/`pluck`/association traversal). Join-type rules still require `permission_scoped` (boot warning fires when both are in play). view_all/modify_all bypasses; nil user follows `nil_user_strategy` (`:deny`/`:raise` fail closed to an empty relation). Tenant scoping and host `default_scope`s are preserved in both declaration orders. Per-model opt-out via `self.permission_forge_auto_scope = false`.
  - **Level 2 — DETECT (`config.unscoped_query_detection = :log | :raise`).** A `sql.active_record` subscriber flags SELECT/UPDATE/DELETE statements on protected tables that bypassed a permission-scoped path (scoped paths carry a `/* pf_scoped */` annotation). Environment-gated via `unscoped_query_detection_environments` (default dev/test); `:raise` surfaces `PermissionForge::UnscopedQueryError` at the offending call site. With Level 1 on, detection flags exactly the true escapes: `unscoped`, `find_by_sql`, raw SQL.
  - **Level 3 — Postgres Row-Level Security (`config.database_row_level_security`).** `bin/rails generate permission_forge:rls` installs policies compiled from filter-type rules with *dynamic membership* (assign/revoke needs no resync; only rule-content edits do — `rake permission_forge:rls:sync`, drift detected via policy-comment digest + boot warning + `rls:status`). Runtime plumbing: `PermissionForge::RLS.with_user(user) { }` (transaction-local) and `set_user!`/`clear_user!` for around_action. Enforced below ActiveRecord: `unscoped` and raw SQL are filtered by the database. Muting sets cancel view_all bypasses dynamically; missing session variable follows `nil_user_strategy`; **only unconditional sets grant the DB-level view_all bypass** (a consent/IP/hours-gated set granting view_all never widens RLS access while its condition can't be evaluated in SQL — found by GDPR audit, enforcement-tested).
  - `PermissionForge.without_permission_scope { }` — nesting-safe escape hatch suspending Levels 1–2 for intentional unscoped access.
  - New Postgres CI job + `rake test:rls` enforcement suite (runs as a non-superuser role; skips cleanly without Postgres).
- Boot warnings: join-type rules under Level 1, `:raise` detection configured for production, RLS enabled on a non-Postgres adapter, RLS policy drift.

### Fixed

- **`equal`/`is_null` rule predicates no longer crash `Model.new`/`create` under a `default_scope`.** Operator predicates built on SQL-literal columns are now wrapped in `Arel::Nodes::Grouping`, so Rails' `scope_for_create` attribute inference skips them instead of raising `NoMethodError` (and rule values can never leak into new-record attributes).
- **The install migration template now adds the tenant column to all 8 tables** when `--tenant` is given — previously only `permission_set_groups` got it, so a multi-tenant install would fail `acts_as_tenant` scoping on the other 7 models. Single-tenant installs are unaffected (no tenant column is rendered without `--tenant`).
- **The HTML admin UI now enforces the `is_editable` lock.** Update/destroy of a record flagged `is_editable: false` redirects with a flash alert instead of mutating, matching the API's 403 behavior. New i18n key `permission_forge.flash.not_editable` (en/sq/mk).
- The boot warning for missing HTTP Basic Auth credentials now names the real config option (`http_basic_auth_user`, previously the nonexistent `http_basic_auth_username`).

### Changed (behavior)
- **Service result keys renamed `regenerated:` → `invalidated:`** in `ExpiredAssignmentCleaner`, `BulkPermissionSetAssignment`, and `ConsentWithdrawalHandler` — the counters have counted cache invalidations (lazy rebuild) since 0.10.0, and the old name was misleading. The API bulk-assignment response (`POST .../users/bulk`) returns `invalidated` accordingly, and the `permission_forge:cleanup_expired_assignments` rake output wording matches.

### Internal
- Test suite grown from 899 to 1090 tests (HTML admin controllers, application helper, response renderer, MaskedAttributes diagnostics/write-guard edges, engine boot warnings, install migration template, permissions_hash memoization, dropdown cap). All gates green: RuboCop, Reek, i18n-tasks health.

## [0.10.0] - 2026-07-14

Security & correctness hardening release. **Contains behavior changes** (all pre-1.0, documented below). No changes to the cached permission-hash public structure.

### Security — fixed

- **Revocation now takes effect immediately (critical).** Removing a user's permission-set assignment — via the admin UI, the JSON API single-user endpoint, or cascading `PermissionSet#destroy` — previously left the user's cached permissions live until an unrelated change or the expiry cron ran (with the old `cache_ttl: nil`, that was indefinitely). `PermissionSetUser` now invalidates the affected user's cache on create/update/destroy, so `PermissionSet#destroy` invalidates every previously-assigned user through the `dependent: :destroy` cascade.
- **Read path now fails closed.** `FiltersResponseAttributes` no longer returns raw attributes when an authenticated user has no configured access to a resource — every field is routed through `unconfigured_field_strategy` (default `:block`). `masked_field?` reports unconfigured fields as masked under `:block`/`:mask_all`. Unknown `unconfigured_field_strategy` values fall back to `:block`, never pass-through. New `response_filter_nil_user_strategy` (`:bypass` default / `:block`) controls the no-current-user case.
- **Cache miss is no longer fail-open.** `permissions_hash` is now read-through: a miss (eviction, TTL expiry, flush) rebuilds in the *current* request rather than silently returning `{}`.
- **Muting sets now revoke field variants.** A muting set revoking `user_id` (or `price_cents`) now also revokes its `user_uuid` (or `price`) variant — previously the variant stayed readable.
- **Row-level rule columns use real identifier quoting** (`quote_table_name` / `quote_column_name`) instead of the previous no-op `sanitize_sql`, hardening against a malformed `field_name` reaching SQL even if a rule bypassed model validation.
- **Masked values can no longer be persisted back.** New `masked_write_protection` (`:skip` default) prevents a callback that reads a masked/hidden value and writes it back from corrupting the stored column.
- **Activation conditions evaluate against the right principal.** Cross-user permission changes now *invalidate* affected users (rebuilt lazily in each user's own request) instead of rebuilding in the editing admin's request context. Conditional sets get a short cache TTL (`conditional_set_cache_ttl`, default 300s) so IP/hours changes go stale quickly.
- **API CSRF posture.** The API base controller now uses `protect_from_forgery with: :null_session` instead of unconditionally skipping forgery protection, neutralizing cross-site form POSTs against session-authenticated deployments while leaving token clients unaffected.
- **is_editable is enforced** on API create/update/destroy (records flagged `is_editable: false` return 403).
- **Authorization hook coverage.** `api_action_authorization` now gates create/update/destroy (not just clone); `api_assignment_authorization` now gates single-user revoke and group-user create/destroy.
- **No internal error leakage.** `generate_fields` (API + HTML) now logs the exception and returns a generic message instead of echoing `e.message`.
- **Resource#name is validated** as a Ruby constant path (it is resolved via `safe_constantize`).
- **HTML locale switcher** no longer reflects arbitrary query parameters through `url_for` (removes an off-site link-injection primitive).
- **Dependency CVEs patched**: puma, sqlite3, oj, nokogiri, net-imap, json, concurrent-ruby, crass, websocket-driver bumped in the dev lockfile; `bundle-audit` is now clean.
- **Accept-Language parsing** fixed to match bare tags (`en`) and always reset locale per request (was leaking across requests on reused threads).
- **`extra_fields` can no longer unmask a configured field.** A host-declared extra field whose name collides with a DB-configured `ResourceField` is now strictly additive — it no longer overwrites the configured entry's `mask_access`/`edit_access` (previously a name collision stripped masking and granted edit).
- **Config options are no longer frozen at gem-require time.** `config.user_class` (and `audit_user_class`) associations and the `audit_trail_enabled` toggle are now honored — associations are re-declared after host initializers load, and the audit callbacks check the toggle at runtime. Previously `user_class`/`audit_trail_enabled`/`audit_user_class` set in the initializer were silent no-ops.
- **Duplicate `ResourceField` rows are blocked** — a unique index on `(resource_id, name)` plus a model validation (a duplicate row with `mask_access: false` could otherwise silently unmask the field via mask AND-logic). Companion uniqueness validations added on `PermissionSetUser`/`PermissionSetGroupUser` so a repeat assignment returns 422 instead of a `RecordNotUnique` 500. Run `bin/rails generate permission_forge:upgrade` to add the index (and de-dup) on existing installs.
- **Masked write-back protection now survives a request boundary.** The guard additionally compares an incoming write to the mask of the *currently-persisted* value, so the classic form roundtrip (render `********`, submit it back on a freshly-loaded record) no longer overwrites the stored value — the previous ledger only covered same-instance read-modify-write.
- **`find_by` honors its nil contract.** A genuinely missing record returns `nil` (matching stock Rails) instead of raising `NotAuthorizedError`; the error is now raised only when the record exists but a rule denies it.
- **`find_by` no longer resurrects default-scoped rows.** The internal fallback uses `where(nil)` instead of `unscoped`, preserving a host model's `default_scope` (e.g. soft-delete) and the tenant scope.

### Added

- `Model.permission_scoped` — a rule-constrained, chainable relation (`.where`, `.first`, `.find`, `.count`), plus a `find_by!` override, extending row-level enforcement beyond `find_by`.
- `User#invalidate_permissions(tenant_id:)` — deletes a user's cached hash so the next read rebuilds it.
- Config: `conditional_set_cache_ttl`, `response_filter_nil_user_strategy`, `masked_write_protection`.
- **`config.conditional_sets_strict_mode`** (default `false`) — when `true`, a permission set with activation conditions (session flag / `allowed_ips` / login hours) is treated as **inactive** when `request_context_resolver` returns a blank context, so an unwired resolver can no longer silently leave IP/hours/consent restrictions unenforced. A boot warning fires when conditional sets exist without a context resolver. **Default flips to `true` in the next major.**
- **`config.api_require_authorization`** (default `false`) — when `true`, API mutation and assignment endpoints deny (403) if `api_action_authorization` / `api_assignment_authorization` is unset, closing the "`api_auth` proves identity but not admin-ness" escalation. A boot warning fires when the API is enabled without both authorization lambdas. **Default flips to `true` in the next major.**
- `bin/rails generate permission_forge:upgrade` — migration generator that de-dups and adds the `resource_fields` unique index for pre-existing installs.
- `Configuration#field_variants_for` — shared variant computation used by the granting and muting phases.
- CI: dedicated `security` job running Brakeman and bundler-audit.
- CI: the Rails matrix now actually exercises each version via per-Rails gemfiles (`gemfiles/rails_*.gemfile` selected through `BUNDLE_GEMFILE`) — previously every cell installed the same latest Rails. The dummy test app now eager-loads so the admin-UI controllers/views are covered.
- The install initializer template now documents admin-UI Basic Auth, activation-condition context, and the two new secure-default flags.

### Changed (behavior)

- **`cache_ttl` now defaults to `3600`** (was `nil`/never-expire) as a staleness backstop; the effective TTL is clamped to `conditional_set_cache_ttl` for conditional sets and to the soonest assignment `expires_at`.
- Cross-user permission changes now **invalidate** caches (lazy rebuild) rather than eagerly rebuilding; deactivated users are invalidated too (fixes stale cache on reactivation).
- Permission sets are merged in a deterministic order (`created_at, id`) so "first `mask_strategy` wins" is stable.
- `PermitsAttributes` is now non-mutating (returns a new hash) and filters nested `*_attributes` against the association's own resource when configured (falling back to the parent otherwise).
- Row-level `field_value` is used verbatim — the undocumented `_id` → integer coercion was removed (`'current_user'` substitution is unchanged).

### Internal

- `PermissionRuleApplier` happy path is now a single existence check (per-rule queries only run when access is denied).
- `MemoryCache` is mutex-guarded and dups on write; `RailsCache#clear` logs loudly when the store can't honor a bulk clear.
- All gates green: 899 tests / 0 failures, RuboCop 0 offenses, Reek 0 warnings, Brakeman 0 warnings, bundler-audit clean, i18n-tasks health perfect across en/sq/mk.

## [0.9.0] - 2026-05-03

### Added
- **MaskedAttributes concern** — model-level field masking that auto-applies to managed models. Direct AR readers (e.g. `customer.email`) now route through PermissionForge's masking logic instead of bypassing it via AR's generated attribute methods.
  - New `MaskedAttributesSettings` configuration module
  - `auto_apply_masked_attributes` config — auto-applies the concern to every model with a matching `Resource` row
  - `omit_hidden_in_attributes_hash` and `hidden_attribute_value` config options
  - Diagnostic helpers: `MaskedAttributes.explain(record, attr)` and `.explain_all(record)` for debugging field decisions
- **AttributeAccessGuard service** — centralizes per-attribute access decisions (passed/masked/hidden/unconfigured/bypassed) shared by `MaskedAttributes` reads and `FiltersResponseAttributes`
- **User list resolver + label formatter** — `config.user_list_resolver` and `config.user_label_formatter` lambdas for customizing the admin UI's user-assignment dropdown
- **Search in resources index** — search input with clear-query support
- **Assignment expiration UI** — datetime picker on the user assignment form
- **`PermissionForge::BUNDLED_LOCALES`** — canonical fallback for the locale dropdown when `config.available_locales` is unset

### Fixed
- Locale fallback now uses `BUNDLED_LOCALES` (`[:en, :sq, :mk]`) instead of `I18n.available_locales`, so the admin UI dropdown only shows locales the gem actually supports (no more host-app/Faker pollution)
- `module_eval` for per-column attribute readers replaced with `define_method` — safer code generation, brakeman-clean
- Two pre-existing test bugs in `assert_raises(Class, /regex/)` calls (invalid Minitest API)

### Internal
- All static analysis clean: rubocop 0 offenses, reek 0 warnings, brakeman 0 warnings
- Extracted `pf_compose_name` and `pf_format_name_and_email` helpers from `pf_default_user_label`
- `MaskedAttributes#guard_attributes_hash` refactored to `filter_map { ... }.to_h`
- `MaskedAttributes.decide` converted to keyword args

## [0.8.0] - 2026-04-28

### Added
- **Rails 8.1 support** — gemspec dependency upper bound raised to `< 8.2` for `activerecord`, `activesupport`, and `railties`. Tested against Rails 8.1.3 and Ruby 3.4.5 / 3.4.7.
- CI matrix now includes Rails 8.1 alongside 7.1, 7.2, and 8.0.

## [0.7.0] - 2026-03-24

### Added
- **Multi-Tenancy (acts_as_tenant)** — optional integration with acts_as_tenant for full tenant isolation
  - New `config.tenant_model` / `config.tenant_column` configuration (nil = disabled, fully backward compatible)
  - New `HasTenantScoping` concern — conditionally applies `acts_as_tenant` to all 8 models
  - Engine initializer applies tenant scoping after configuration is loaded
  - Tenant-aware cache key: `tenant_#{id}_user_#{id}` prevents cross-tenant cache collisions
  - `PermissionScopedFindable` uses `tenant_safe_find_by` to preserve tenant scope in fallback queries
  - Migration generator accepts `--tenant=Account` to add tenant column to all tables
  - Cross-tenant user sharing: same user, different permissions per tenant
  - All services (DashboardStats, ExpiredAssignmentCleaner, GdprFieldAuditor, etc.) auto-scoped via default scope
  - New doc: `docs/multi-tenancy.md`
- **Activation Conditions** — unified conditional activation system for permission sets (Salesforce-inspired)
  - **Session-Based Permissions**: `requires_session_flag` — set only activates when session flag is present (e.g., after MFA step-up)
  - **IP Range Restrictions**: `allowed_ips` — comma-separated CIDR ranges, set only activates from matching IPs
  - **Login Hour Restrictions**: `allowed_hours_start` / `allowed_hours_end` — set only activates during allowed hours (supports midnight wrap)
  - New `PermissionSetConditionEvaluator` service — evaluates all conditions against a request context
  - New `config.request_context_resolver` lambda — provides `{ ip:, session_flags:, time: }` context at regeneration time
  - `PermissionCacheAccessor` filters conditional sets through evaluator when context is available
  - `conditional?` / `unconditional?` instance methods and `.conditional` / `.unconditional` scopes
  - Hour validations (0-23 range)
  - Admin UI: activation conditions fieldset on permission set form
  - Admin API: all condition columns exposed in serializer and accepted in params
  - i18n: condition labels/hints/placeholders added to all 3 locale files
  - New doc: `docs/activation-conditions.md`
  - Fully backward compatible — default resolver returns `{}`, no filtering occurs
- **Assignment Expiration** — time-bound permission set assignments that auto-expire (Salesforce-inspired)
  - New `expires_at` datetime column on `permission_set_users` table (nullable — nil = never expires)
  - `PermissionCacheAccessor` filters expired assignments before building permission hash
  - `ExpiredAssignmentCleaner` service — removes expired records + regenerates permissions (supports `dry_run:`)
  - `.active_assignments` / `.expired` scopes on PermissionSetUser
  - `expired?` / `active_assignment?` instance methods on PermissionSetUser
  - `BulkPermissionSetAssignment` accepts optional `expires_at:` parameter
  - Admin API: `expires_at` exposed in serializer, accepted in create/bulk params
  - Admin UI: datetime picker on user assignment form, expiration status in users table
  - i18n: expiration labels added to all 3 locale files (en, sq, mk)
  - New doc: `docs/assignment-expiration.md`
- **Muting Permission Sets** — permission sets that subtract permissions instead of granting them (Salesforce-inspired)
  - New `is_muting` boolean column on `permission_sets` table (default: `false`)
  - `PermissionHashBuilder` partitions sets into granting/muting, applies granting merge first, then subtracts muting
  - Muting revokes: resource CRUD, view_all/modify_all, field read/edit access, action is_permitted
  - Muting forces: field `mask_access` to `true` when muting field has `mask_access: true`
  - Muting does NOT add row-level rules (subtraction only)
  - `muting?` / `granting?` instance methods on PermissionSet
  - `.muting` / `.granting` scopes on PermissionSet
  - `source_permission_sets` in cache hash now includes `is_muting` flag
  - `ValidatesDependency` skips validation for muting sets (inverted semantics — `delete_access: true` means "revoke delete")
  - Admin UI: muting checkbox on permission set form, muting badge on index/show
  - Admin API: `is_muting` exposed in serializer, accepted in create/update params
  - Deep clone preserves `is_muting` flag
  - i18n: muting labels/hints added to all 3 locale files (en, sq, mk)
  - New doc: `docs/muting-permission-sets.md`

### Changed
- `PermissionHashBuilder#call` now partitions permission sets before processing (internal, no API change)
- `ValidatesDependency` now checks `belongs_to_muting_permission_set?` before enforcing dependency rules
- Migration template includes `is_muting` column on `permission_sets` table

### Tests
- 55 new tests across 4 test files (model, builder, integration, API)
- Edge cases: inactive muting sets, inactive muting resources/fields/actions, multiple stacking muting sets, muting-only users, order independence, disjoint resources

## [0.6.0] - 2026-03-24

### Refactored (non-breaking)
- **PermissionedUser** split into 3 focused concerns: `PermissionCacheAccessor`, `ResourcePermissionChecker`, `FieldMaskChecker`. The original concern is preserved as a composition for backward compatibility.
- **PermissionScopedFindable** query logic extracted to `PermissionRuleApplier` service. Concern remains thin orchestrator.
- **PermissionHashBuilder** field logic extracted to `FieldPermissionMerger` service.
- **PermissionSet/PermissionSetGroup** `deep_clone` extracted to `PermissionSetCloner`/`PermissionSetGroupCloner` services.
- **Resource** `grant_full_access!` extracted to `ResourceWithFieldsBuilder` service.
- **FiltersResponseAttributes** unconfigured field strategies use registry pattern (extensible via `UNCONFIGURED_FIELD_STRATEGIES`).
- **MaskValue** supports custom strategies via `config.custom_mask_strategies` and `MaskValue.strategies`.
- **BulkPermissionSetAssignment** actions use strategy pattern via `ACTION_STRATEGIES`.
- **PermissionSetRule** field value validation delegated to `Operators::Validations`.
- **Api::BaseController** split into `ResponseRenderer`, `Pagination`, `SerializerResolver` concerns.
- **DashboardController** stats extracted to `DashboardStats` service.

### Added
- `config.custom_mask_strategies` — register custom masking strategies without modifying MaskValue
- `PermissionForge::Operators::Validations` — extensible operator validation registry
- DIP: New services accept injectable dependencies (`current_user`, `configuration`, `operator_registry`) with sensible defaults

### DRY improvements
- Extracted shared view partials: `_form_errors`, `_form_actions`, `_empty_state` — eliminates 13 duplicate blocks across forms and index views
- `HasActiveScope` concern — eliminates `scope :active` repeated in 6 models
- `Clonable` service concern — shares clone/duplicate logic between `PermissionSetCloner` and `PermissionSetGroupCloner`
- `NestedResourceLookup` API concern — shares `set_resource` and `find_nested_record` across 3 API controllers
- `HtmlCrudActions` concern — shares `crud_create`, `crud_update`, `crud_destroy` helpers across 5 HTML controllers

### No breaking changes
- All public APIs preserved. Models delegate to services for backward compatibility.
- Permission hash structure unchanged.
- `NotAuthorizedError` namespace unchanged.

## [0.5.0] - 2026-03-23

### Added — Security Audit Remediation

**Phase 1: Critical Model Validations**
- **PermissionSetRule validations** — `operator` inclusion (15 operators), `field_value` presence (except is_null/is_not_null), `join_type` inclusion (3 types), `field_name` presence + format (`/\A[a-zA-Z_][a-zA-Z0-9_.]*\z/`), operator-specific validation (between requires 2 values, in/not_in requires 1+)
- **ResourceField mask_strategy validation** — when `mask_access: true`, `mask_strategy` must be present and one of `full`, `email`, `last4`, `first1_last4`
- **MaskValue strict mode** — raises `ArgumentError` for unknown strategies instead of silent fallback to `full`

**Phase 2: GDPR Configuration Defaults**
- **`gdpr_defaults` now defaults to `true`** — safe-by-default for new installations
- **`config.gdpr_require_explicit_choice`** — when `true`, raises `ConfigurationError` at boot if `gdpr_defaults` was never explicitly set
- **`grant_all: true` respects GDPR masks** — `grant_all` grants read/edit access but does NOT unmask GDPR fields
- **GDPR Masking Disclaimer** — new `docs/gdpr_masking_disclaimer.md` documenting that masking is display-level obfuscation, not GDPR anonymization

**Phase 3: Unconfigured Field Strategy & GdprFieldAuditor**
- **`config.unconfigured_field_strategy`** — choose how unmapped fields are handled in `FiltersResponseAttributes`: `:pass_through`, `:warn` (default), `:mask_all`, `:block`
- **GdprFieldAuditor extended** — now detects unmapped model columns (no ResourceField exists) matching GDPR patterns, in addition to existing unmasked field detection. Report items include `type: :unmasked_field` or `type: :unmapped_column`

**Phase 4: Production Safety & BETWEEN Coercion**
- **Production MemoryCache warning** — logs warning at boot when using in-process MemoryCache in production (permissions will be inconsistent across Puma workers)
- **BETWEEN type coercion** — auto-coerces integer, float, and date string pairs for the `between` operator

**Phase 5: API Hardening**
- **`config.api_stats_require_admin`** — when `true`, the `/api/stats` endpoint returns 403 unless `@admin = true` is set by the auth lambda
- **BulkPermissionSetAssignment nil safety** — gracefully handles `nil` action parameter

**Phase 6: GDPR Pattern Validation & Drift Protection**
- **GDPR pattern regex validation** — invalid regex patterns in `gdpr_field_patterns` raise `ConfigurationError` at config time
- **`rake permission_forge:audit_masks`** — CI-friendly rake task that exits non-zero when GDPR audit finds issues
- **Pattern drift detection** — `config.gdpr_patterns_changed_since_generation?` detects when patterns changed since last `ResourceFieldGenerator` run

**Phase 7: Low-Priority Hardening**
- **HTTP Basic Auth boot warning** — logs warning when HTTP Basic Auth is enabled but credentials are blank
- **PermissionSet name length validation** — `validates :name, length: { maximum: 255 }`
- **`PermissionSetRule.recently_deactivated` scope** — queryable scope for rules deactivated within the last 7 days
- **`config.on_field_filtered` audit hook** — optional lambda called for each field processed by `FiltersResponseAttributes` with `action: :hidden | :masked | :passed`. Errors in the hook are rescued and logged — never break filtering.

### Changed
- **`gdpr_defaults` default: `false` → `true`** — existing apps that explicitly set `gdpr_defaults = false` are unaffected
- **`unconfigured_field_strategy` default: `:warn`** — previously unconfigured fields silently passed through (`:pass_through` behavior). Now logs a warning. Set to `:pass_through` to restore old behavior.
- **GdprFieldAuditor report format** — report items now include a `:type` key (`:unmasked_field` or `:unmapped_column`). Existing fields like `:field_name`, `:suggested_strategy` are preserved.
- **MaskValue load order** — `mask_value.rb` is now required before models (was after) to support `MaskValue::STRATEGIES` constant in ResourceField validation

### Performance
- **Zero measurable regression** on hot paths (cache lookups, read-path filtering, row-level rules)
- Read-path: +2.7% on mixed access scenario (from audit hook nil-check overhead)
- Cache lookups: unchanged (~0.026ms/call)
- Row-level rules: unchanged (~0.28ms/rule)
- Full benchmark comparison in [docs/benchmarks.md](docs/benchmarks.md#historical-v050-security-audit-impact)

### New Config Options

| Option | Default | Description |
|--------|---------|-------------|
| `gdpr_require_explicit_choice` | `false` | Raise at boot if `gdpr_defaults` not explicitly set |
| `unconfigured_field_strategy` | `:warn` | How to handle unmapped fields in read-path |
| `on_field_filtered` | `nil` | Audit hook for field-level compliance logging |
| `api_stats_require_admin` | `false` | Gate dashboard stats behind admin flag |

### New Constants

| Constant | Location | Description |
|----------|----------|-------------|
| `PermissionSetRule::OPERATORS` | `Operators::Constants` | Frozen array of 15 valid operators |
| `PermissionSetRule::JOIN_TYPES` | `Operators::Constants` | Frozen array of 3 valid join types |
| `MaskValue::STRATEGIES` | `Services::MaskValue` | Frozen array of 4 valid mask strategies |
| `BulkPermissionSetAssignment::VALID_ACTIONS` | `Services::BulkPermissionSetAssignment` | `%i[assign revoke]` |

### Tests
- **72 new tests** (446 → 518 total), 96.11% line coverage
- New test files for all validation, configuration, and service changes

## [0.4.0] - 2026-03-11

### Added
- **15 Operators** — expanded from 6 to 15 row-level rule operators
  - Comparison: `equal`, `not_equal`, `less_than`, `greater_than`, `less_than_or_equal`, `greater_than_or_equal`
  - Set: `in`, `not_in`
  - String: `contains`, `not_contains`, `starts_with`, `ends_with`
  - Range: `between`
  - Null: `is_null`, `is_not_null`
- **ViewAll / ModifyAll** — resource-level permissions that bypass all row-level rules (Salesforce-inspired)
  - `can_view_all?` and `can_modify_all?` helpers on PermissionedUser
  - `PermissionScopedFindable` automatically skips rules when enabled
- **Dependency Validations** — enforced at model level
  - `edit_access` requires `read_access` (on Resource and ResourceField)
  - `delete_access` requires `read_access` (on Resource)
  - `modify_all` requires `view_all` (on Resource)
  - `mask_access` requires `read_access` (on ResourceField)
- **Bulk Assign/Revoke** — `BulkPermissionSetAssignment` service for batch user ↔ permission set operations with single cache regeneration pass
- **YARD Documentation** — minimal `@param`, `@return`, `@example` docs on all public APIs (PermissionedUser, PermissionScopedFindable, all services, Operators::Registry)

### Changed (Internal — no breaking changes)
- **Strategy Pattern: Operators::Registry** — replaced 15-branch case/when in `PermissionScopedFindable` with frozen Hash registry of callable operator objects. O(1) lookup, open/closed for extension.
- **HasPermissionSetUsers concern** — extracted duplicated `users_on_permission_set` logic from 5 models into a shared concern with 3 strategies (`:self`, `:direct`, `:via_resource`)
- **ValidatesDependency concern** — extracted 5 identical validation methods across Resource and ResourceField into a declarative DSL (`validates_dependency :field, requires: :other`)
- **CrudActions concern** — extracted duplicate CRUD methods from 4 API controllers into a Template Method concern (index/show/create/update/destroy)

### Performance
- Read-path overhead improved: ~0.05ms/record (was ~0.08ms)
- Cache lookups improved: ~0.046ms/call (was ~0.07ms)
- Write-path overhead: ~0.10ms/request (was ~0.15ms)

### Fixed
- **Resource `label` column** — added `label` field to resources table in install migration and dummy schema for human-readable resource names in the admin UI
- **Resource uniqueness** — added `validates :name, uniqueness: { scope: :permission_set_id }` and a composite unique index (`permission_set_id`, `name`) to prevent duplicate resources within a permission set
- **Auto-generate fields idempotent** — `ResourceFieldGenerator` now skips columns that already have a `ResourceField` record, preventing duplicates on repeated use
- **Admin UI: Resource form** — added permission set dropdown to the new resource form, preventing `NOT NULL` constraint errors on `permission_set_id`
- **Admin UI: User assignment** — `PermissionSetUsersController#create` now uses `find_by` instead of `find`, returning a translated flash error instead of crashing with `RecordNotFound` when the user doesn't exist
- **Admin UI: Resource create** — added `NotNullViolation` rescue in `ResourcesController#create` so missing `permission_set_id` renders the form with validation errors instead of a 500
- **Admin UI: i18n completeness** — added `permission_set_label`, `permission_set_prompt`, and `user_not_found` i18n keys to all 6 locales
- **Security: Brakeman SQL injection** — rewrote all 15 operators in `Operators::Registry` from raw SQL string interpolation to Arel node methods (`.eq()`, `.lt()`, `.matches()`, etc.), eliminating all 19 Brakeman warnings

## [0.3.0] - 2026-03-10

### Added
- **Admin JSON API** — built-in RESTful JSON endpoints for managing permissions programmatically
  - 9 API controllers under `PermissionForge::Api::` namespace
  - Full CRUD for permission sets, resources, fields, actions, rules, groups
  - Clone permission set, auto-generate fields, dashboard stats
  - Lightweight built-in serializers with AMS override support
  - Configurable pagination, record identifier, and authentication
- **API Authentication** — 3-tier: lambda auth, base controller inheritance, or locked-by-default
- **Configuration** — `api_enabled`, `api_auth`, `api_base_controller_class`, `api_pagination_handler`, `api_record_identifier`, `api_serializer_overrides`

### Fixed
- **HTML Admin UI** — added `mask_access` checkbox and `mask_strategy` dropdown to resource fields form

## [0.2.0] - 2026-03-10

### Added
- **FiltersResponseAttributes** — read-path attribute filtering service (parallel to write-path `PermitsAttributes`)
  - Removes fields without `read_access`, masks fields with `mask_access`, unconfigured fields pass through
  - Framework-agnostic — works with any serializer (AMS, Blueprinter, jbuilder, etc.)
  - Non-mutating (returns new hash), single cache read, O(n) per object
- **Masked Attributes** — field-level masking with `mask_access` and `mask_strategy` columns on ResourceField
  - 4 built-in strategies: `full`, `email`, `last4`, `first1_last4`
  - `MaskValue` service for applying masks to values
  - `masked_field?`, `mask_strategy_for`, `field_permissions` helpers on PermissionedUser
- **GDPR Defaults** — auto-mask PII fields when generating resource fields
  - `config.gdpr_defaults = true` enables automatic masking on field creation
  - `DEFAULT_GDPR_FIELD_PATTERNS` covers email, phone, name, address, SSN, IBAN, DOB, IP
  - `config.gdpr_field_patterns` for extending or overriding patterns
  - `GdprFieldAuditor` service to scan existing fields for unmasked GDPR-sensitive data
- **Custom Resource Actions** — admin-configurable actions per resource (sync, export, approve, etc.)
  - New `ResourceAction` model (8th model) with `name`, `is_permitted`, `is_active`
  - `can?(action, resource)` generic method on PermissionedUser — delegates CRUD, checks custom actions
  - Actions included in cached permission hash under `actions:` key
  - `PermissionSet#deep_clone` clones resource actions

### Changed
- Cache format: field entries now include `mask_access` and `mask_strategy` (additive, backward-compatible)
- Cache format: resource entries now include `actions` hash (additive, backward-compatible)
- `PermissionHashBuilder` includes mask metadata and resource actions in output
- Migration template includes `resource_actions` table and mask columns on `resource_fields`

### Fixed
- **Multi-set merge: most permissive wins** — when a user belongs to multiple permission sets:
  - `mask_access`: changed from last-wins to AND logic (FALSE = unmasked wins)
  - `mask_strategy`: changed from last-wins to first-wins (`||=`)
  - Resource action `is_permitted`: changed from last-wins to OR logic (TRUE wins)
  - Resource CRUD and field read/edit already used `||=` (TRUE wins) — no change needed

## [0.1.0] - 2026-03-10

### Added
- Initial release
- Configuration DSL with configurable user resolution, cache backend, table prefix
- 7 ActiveRecord models: PermissionSet, PermissionSetUser, PermissionSetGroup, PermissionSetGroupUser, Resource, ResourceField, PermissionSetRule
- PermissionedUser concern (permission generation, caching, access checks)
- PermissionScopedFindable concern (row-level query enforcement)
- PermissionsRegenerator concern (cascading permission refresh)
- HasUuid and HasAuditTrail utility concerns
- Cache backends: Redis, Memory, Null
- PermissionHashBuilder, PermitsAttributes, ResourceFieldGenerator services
- Install generator (migration + initializer)
- Admin API generator (controllers, serializers, routes)

[Unreleased]: https://github.com/fetijashari/permission_forge/compare/v0.14.1...HEAD
[0.14.1]: https://github.com/fetijashari/permission_forge/compare/v0.14.0...v0.14.1
[0.14.0]: https://github.com/fetijashari/permission_forge/releases/tag/v0.14.0
