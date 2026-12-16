# Custom Permissions

> This release lets you declare custom permissions, store them on a Permission Set ([Storage](#storage)), check them
> ([Checking](#checking)), require them in a controller ([Guarding a controller](#guarding-a-controller)) and manage
> them in the admin ([In the admin](#in-the-admin)) and the
> [JSON API](admin-api.md#custom-permissions-nested-under-permission-set).

A custom permission is a permission that belongs to no model: "may view the sales dashboard", "may export the
monthly report". Resources, fields and actions all hang off a model; a custom permission has a key of its own.

## Declaring

Declare each custom permission once, in an initializer:

```ruby file=config/initializers/custom_permissions.rb
PermissionForge.configure do |config|
  config.custom_permission 'reports.sales_dashboard.view',
                           label: 'View sales dashboard',
                           description: 'Open the sales dashboard and its charts.',
                           category: 'Reports'
  config.custom_permission 'reports.monthly.export', label: 'Export the monthly report', category: 'Reports'
  config.custom_permission 'exports.customers_csv.run', category: 'Exports'
end
```

`config.custom_permission(key, label: nil, description: nil, category: nil)` takes:

| Argument | Required | What it is |
|---|---|---|
| `key` | yes | The permission's name, a String (or a Symbol, stored as its String). |
| `label:` | no | The name people see. Without one (and without a translation, below) the key itself is shown. |
| `description:` | no | One sentence on what the permission allows. |
| `category:` | no | The group it is listed under. Without one it is in the `nil` group. |

`label:`, `description:` and `category:` are Strings or `nil`; a blank String counts as `nil`. Anything else raises
`PermissionForge::ConfigurationError`.

### Keys

A key is two or more segments joined by dots. Each segment starts with a lower-case letter, followed by lower-case
letters, digits or underscores. A key is at most 100 characters, plain ASCII. No segment after the first may be
`label` or `description`: those are the names the translations are looked up under (below), so such a key would take
another key's translation.

| Key | |
|---|---|
| `reports.sales_dashboard.view` | accepted |
| `billing_v2.invoice.export` | accepted |
| `reports` | refused: one segment (the namespace is required) |
| `Reports.view` | refused: upper case |
| `reports.sales dashboard` | refused: a space |
| `reports..view`, `reports.`, `.reports` | refused: an empty segment |
| `reports.2fa` | refused: a segment starts with a digit |
| `reports.view.label`, `reports.description` | refused: `label` or `description` after the first segment |
| `reports.view` and `reports.view.export` | both accepted: one key may be a dotted prefix of another |

A malformed key raises `PermissionForge::ConfigurationError` when the initializer runs, so the application does not
boot with it. The error message quotes at most 120 characters of the key.

### Where to declare

Declare in an initializer, which runs once per boot. Declaring a key again with exactly the same arguments is no
change, so a `Rails.application.config.to_prepare` block that runs again after a code reload is tolerated; declaring it
again with any other argument (another label, a category added) raises `PermissionForge::ConfigurationError`.

### Declaring from an engine

Declarations accumulate, in the order they run, across every `PermissionForge.configure` block: an engine or plugin
declares its own in its initializer, and the application declares the rest. Two different declarations of the same
key raise, whoever made them, so give an engine's keys their own first segment (`my_engine.reports.view`).

## Reading what was declared

`PermissionForge.custom_permissions` is the registry: frozen and read-only, in declaration order.

```ruby run
registry = PermissionForge.custom_permissions
registry.declared?('reports.sales_dashboard.view') # => true
registry.declared?('reports.sales_dashboard.edit') # => false
registry.keys # => ["reports.sales_dashboard.view", "reports.monthly.export", "exports.customers_csv.run"]
registry.by_category.keys # => ["Reports", "Exports"]

entry = registry.fetch('reports.sales_dashboard.view')
entry.key # => "reports.sales_dashboard.view"
entry.category # => "Reports"
```

| Method | Answers |
|---|---|
| `declared?(key)` | whether the key was declared (`false` for anything that is not a String or Symbol) |
| `fetch(key)` | the entry; raises `PermissionForge::UnknownCustomPermissionError` (an `ArgumentError`) for a key nobody declared |
| `each`, `to_a`, and the rest of `Enumerable` | the entries, in declaration order |
| `keys`, `size`, `empty?` | the keys in declaration order, how many, whether there are none |
| `by_category` | a frozen Hash: category (or `nil`) to its entries, the categories in the order they were first declared |

Each entry is a frozen value object (`PermissionForge::CustomPermissions::Entry`) with `key`, `label`, `description`
and `category`, plus `declared_label` and `declared_description` (the texts given to `config.custom_permission`).
`to_h` (or `to_h(locale: :sq)`) answers `key`, `category` and the `label` and `description` as resolved for the
locale, not the declared texts. Every text is a plain frozen String: a label given as an `html_safe` String (or
translated as one) comes back without the flag, so a view escapes it like any other text.

Entries and registries are built only from declarations: neither can be marshaled (`Marshal.dump` raises
`TypeError`). A declaration builds a new registry; nothing changes one in place. A registry read before a declaration keeps the
entries it had.

## Storage

A Permission Set holds custom permissions as rows of `permission_set_custom_permissions` (with your table prefix;
the migration is in the install, and in `permission_forge:upgrade` for an existing install: see the
[migration guide](migration-guide.md#upgrading-to-016-custom-permission-storage)). A row on a granting set is a
grant; a row on a [Muting Permission Set](muting-permission-sets.md) is a mute. There is no "permitted" flag: the row
is the grant. A person's permission hash takes the rows of the sets they hold, and [`custom_permission?`](#checking)
checks them.

```ruby run
set = PermissionForge::PermissionSet.create!(name: 'Sales reporting')
row = set.custom_permissions.create!(key: 'reports.sales_dashboard.view')
row.is_active # => true
set.custom_permissions.pluck(:key) # => ["reports.sales_dashboard.view"]

refused = set.custom_permissions.create(key: 'reports.sales_dashboard.edit')
refused.errors.of_kind?(:key, :undeclared) # => true
```

`PermissionForge::PermissionSetCustomPermission` has:

| Column | What it holds |
|---|---|
| `uuid` | The row's public id (unique). |
| `permission_set_id` | The set that holds it (a foreign key, required). |
| `key` | The custom permission's key, at most 100 characters. |
| `is_active` | `false` keeps the row but switches it off (default `true`). |
| the tenant column | With [multi-tenancy](multi-tenancy.md): always the tenant of its set. |
| `created_by_id`, `updated_by_id`, timestamps | As on the other tables. |

What a row may be:

- **One row per key and set**: a second row with the same key on the same set is refused (`key` is `:taken`), and
  the unique index `idx_pf_pset_custom_perms_unique` backs it when two requests race.
- **Its key is declared when the row is created**: a malformed key is `:invalid`, a key nobody declared
  `:undeclared`.
- **The key, the set and the tenant never change** once the row exists: they are read-only attributes
  (`update_attribute` and `update_columns` raise `ActiveRecord::ActiveRecordError`; an assignment raises
  `ActiveRecord::ReadonlyAttributeError` when Active Record's `raise_on_assign_to_attr_readonly` is on, the default
  from `load_defaults 7.1`), and a save that changes one anyway is refused (`:immutable`). To move a permission,
  destroy the row and create another. Only `is_active` changes.
- **Past the validations too**: a create with `save(validate: false)` is still refused (the save answers `false`)
  when the key is not declared or the set belongs to another tenant, judged by the set as stored. A grant of another
  tenant than its set, written by SQL past the model, grants nothing (the permission hash leaves it out); such a mute
  still mutes, since a mute only takes away. The [security audit](security-audit.md) reports both as
  `custom_permission_tenant_mismatch` (Medium).
- **A key that is no longer declared** (its declaration was removed) leaves an *orphan* row. An orphan still loads, can
  be switched off and destroyed, and is copied with its set: removing a declaration never makes a row unreadable or a
  set impossible to copy. `PermissionSetCustomPermission.undeclared_rows` lists the orphans (an Array, loaded in one query; it chains after a relation such as `includes(:permission_set)`), and the
  [security audit](security-audit.md) reports them as `undeclared_custom_permissions` (Low when one is active on a
  granting set, else Info). **Declaring the key again brings the orphans back as they are stored**: every active
  orphan on a granting set grants again, for each holder as soon as their cached permissions are rebuilt
  ([Declarations and the cache](#declarations-and-the-cache)). If those grants are no longer meant, remove the orphan
  rows (the audit lists them) before you declare the key again: in the set's Custom permissions tab, or all of them with
  `bin/rails permission_forge:custom_permissions:purge_orphans DRY_RUN=false` ([In the admin](#in-the-admin)).

Every create, update and destroy is an [audit event](audit-log.md) (`permission_set_custom_permission.created`,
`.updated`, `.destroyed`) naming the set, and invalidates the cached permissions of the set's holders. Destroying a set
destroys its rows (an event each), and copying a set (`set.deep_clone`) copies them, orphans and switched-off rows
included. `PermissionForge::Admin::EditableLock` counts the rows of a set with `is_editable: false` as locked, like
the set's resources; as for every lock, the models themselves do not refuse a write.

Code deployed before the migration has run works without the table: destroying or copying a set, erasing a person and
the security audit skip it. Ask before reading it yourself:

```ruby run
PermissionForge::PermissionSetCustomPermission.table? # => true
```

With a current tenant, even building `set.custom_permissions` reads the table's columns, so a missing table raises
there.

## Checking

`user.custom_permission?(key)` (or `PermissionForge.custom_permission?(user, key)`, which also takes `nil`) answers
whether the person holds a custom permission:

```ruby run
dave = User.find_by!(email_address: 'dave@example.com')
reporting = PermissionForge::PermissionSet.create!(name: 'Reporting')
reporting.custom_permissions.create!(key: 'reports.sales_dashboard.view')
reporting.custom_permissions.create!(key: 'reports.monthly.export')
PermissionForge::PermissionSetUser.create!(user: dave, permission_set: reporting)

dave.custom_permission?('reports.sales_dashboard.view') # => true
PermissionForge.custom_permission?(dave, 'reports.monthly.export') # => true
dave.custom_permission?('exports.customers_csv.run') # => false
PermissionForge.custom_permission?(nil, 'reports.sales_dashboard.view') # => false

no_exports = PermissionForge::PermissionSet.create!(name: 'No exports', is_muting: true)
no_exports.custom_permissions.create!(key: 'reports.monthly.export')
PermissionForge::PermissionSetUser.create!(user: dave, permission_set: no_exports)

dave.custom_permission?('reports.monthly.export') # => false
dave.custom_permission?('reports.sales_dashboard.view') # => true
```

A person holds a custom permission when an active row with its key sits on an active granting set they hold, and no
active muting set they hold has an active row with the same key (mute wins, as for resources). Everything that decides
which sets count for the other checks decides it here too: [activation conditions](activation-conditions.md) and
`conditional_sets_strict_mode`, [expiring assignments](assignment-expiration.md) and switched-off sets. As for every
grant, only a set assigned to the person counts: a [permission set group](permission-set-groups.md) grants nothing. With [multi-tenancy](multi-tenancy.md) a person holds
the custom permissions of the sets they hold in the current tenant.

- **No admin bypass.** An administrator holds a custom permission only when one of their sets does.
- **A `nil` user holds none**, whatever `nil_user_strategy` says.
- **A key nobody declared** raises `PermissionForge::UnknownCustomPermissionError` (the default), or answers `false`
  and logs the warning `unknown_custom_permission` with `unknown_custom_permission_strategy = :deny` (see
  [below](#the-unknown-key-option)). An orphan row (its key no longer declared) never grants: only declared keys enter
  the hash.
- **The check is free after the first one.** The rows are read once, with the rest of the person's permissions (one
  indexed query, none when nothing is declared; on PostgreSQL inside an open transaction, plus a SAVEPOINT / RELEASE
  pair, so a failed read does not abort that transaction), and cached with them; the checks read the user instance's memo, with
  no query and no cache read.
- **When the rows cannot be read** (the migration has not run, or the database refused the query), the hash is built
  without them: every custom permission is denied, the grants too, the warning `custom_permissions_unreadable` is
  logged, and that hash is cached for at most a minute, so the next rebuild tries again. The other permissions are
  unaffected.

Changing a row, a set or an assignment invalidates the cached permissions of the people it reaches, as for any other
grant. The hash keeps the answers under `permissions[:custom_permissions]` (see
[architecture.md](architecture.md#cache-structure)); read them through `custom_permission?`, which grants only on an
exact `true`.

### Declarations and the cache

The cached hash holds the declared keys of the process that built it, and a change of the declarations alone (a
deploy) invalidates nothing. Both directions stay safe:

- **A key declared since** is missing from an entry built before it, so that entry denies it, the grants too, until
  the person's permissions are rebuilt: at their next invalidation, or when the entry ends after `cache_ttl`.
- **A key no longer declared** never grants from an older entry: `custom_permission?` asks the declarations first, and
  raises or denies as for [a key nobody declared](#the-unknown-key-option).

To make a new key (or a declared-again orphan) take effect for everyone at once, run
`bin/rails permission_forge:cache:clear` once the deploy that declares it is complete. The entries carry no digest of
the declarations on purpose: during a rolling deploy, processes with different declarations would otherwise replace
each other's entries on every request.

## Guarding a controller

A controller with no model behind it (a dashboard, a report, an export) requires a custom permission with
`require_custom_permission`:

```ruby fragment
class SalesDashboardsController < ApplicationController
  include PermissionForge::Concerns::CustomPermissionGuard

  require_custom_permission 'reports.sales_dashboard.view'
  require_custom_permission 'reports.monthly.export', only: :export

  def show; end
  def export; end
end
```

`require_custom_permission(key, only: nil, except: nil)` covers every action of the controller, the actions named by
`only:`, or every action but those named by `except:` (a name or a list of names). Every declaration that covers an
action must be held: `export` above needs both keys.

- **The key is checked when the controller loads.** A malformed key raises `ArgumentError`; a key nobody declared
  raises `PermissionForge::UnknownCustomPermissionError` under `unknown_custom_permission_strategy = :raise` (the
  default), so a typo stops the application from booting (or the test from loading the controller). Under `:deny` the
  controller loads and every request to it is refused, with the `unknown_custom_permission` warning. `only:` together
  with `except:`, or a list that names no action, raises `ArgumentError`.
- **An `only:` or `except:` naming an action the controller does not have** (a typo, `only: :exprot`) is caught on
  the first request: under Rails' `raise_on_missing_callback_actions` (on by default in development and test for
  applications created with Rails 7.1 or later) it raises `AbstractController::ActionNotFound`, as Rails does for a
  callback's own `only:`; without it, the declaration covers every action of the controller, so the typo refuses
  instead of leaving the action it meant open.
- **A refusal raises `PermissionForge::ActionNotAuthorizedError`**, the error of the
  [action guard](controller-actions.md), with `reason` `:custom_permission_denied` (`:nil_user_denied` when nobody
  is signed in), the key in `custom_permission`, `user` (nil when nobody is signed in) and `controller_path`;
  `resource` and `action` are `nil`. The guard never renders: unrescued, Rails answers 403. A `rescue_from` handler
  written for the action guard receives these refusals as well, with the same reasons, so the handler in
  [Handling denials](row-level-rules.md#handling-denials) sends a visitor who is not signed in to the sign-in page and
  answers 403 otherwise; `custom_permission` (present only here) tells a custom permission's refusal apart.
- **Nobody signed in is refused** with `:nil_user_denied`, whatever `nil_user_strategy` and
  `action_guard_nil_user_strategy` say: a `nil` user holds no custom permission.
- **Every refusal is an `action.denied` audit event** (group `denied`) with `data.reason` `custom_permission_denied`
  (or `nil_user_denied`), `data.custom_permission` (the key), `controller`, `action_name` and
  `via: custom_permission_guard`, and no model ([audit log](audit-log.md#runtime-access-events-10)).
- **`action_guard_bypass` does not reach it.** Letting administrators past the action guard does not give them custom
  permissions. Its own opt-in is [`custom_permission_guard_bypass`](configuration.md#custom_permission_guard_bypass),
  `nil` (off) by default: a lambda `(user, controller, key)` whose exact `true` lets a signed-in person through,
  published as `rule.bypassed` (`guard_bypass`, `via: custom_permission_guard`).
- **Subclasses inherit the declarations** and may add their own; `skip_before_action :pf_require_custom_permissions!`
  removes the check, as for any callback.

### Callback order

The guard is one `before_action` (`pf_require_custom_permissions!`), added where the concern is included, and it
reads the user from `config.current_user_resolver` when it runs. Include the concern **after** the callback that signs
the user in, as for the [action guard](controller-actions.md#callback-order):

```ruby fragment
class ApplicationController < ActionController::Base
  before_action :authenticate_user!                         # 1. sets Current.user
  include PermissionForge::Concerns::CustomPermissionGuard  # 2. the guard
end
```

In the opposite order the guard sees nobody signed in and refuses every request with `:nil_user_denied` (it never
lets anyone through: a `nil` user holds no custom permission). On an action opened to signed-out visitors (Rails 8's
`allow_unauthenticated_access`), resume the session ahead of the guard with `prepend_before_action :resume_session`,
as the action guard's [Callback order](controller-actions.md#callback-order) shows. Callbacks declared after the
`include` (a record lookup, a rate limit) run after the guard, so a refused request never reaches them.

### In views

A controller that includes the guard gets the view helper `custom_permission?(key)`; add it to every view with
`helper PermissionForge::CustomPermissionHelper` in `ApplicationController`. It answers what the guard would decide
for the current user (`user:` to ask for another), the bypass included, so a link shows exactly when the page opens:

```erb fragment
<% if custom_permission?('reports.sales_dashboard.view') %>
  <%= link_to 'Sales dashboard', sales_dashboard_path %>
<% end %>
```

**The helper and `user.custom_permission?` answer different questions.** The view helper (and `Guard`) answers
whether the request may open the page, so a person `custom_permission_guard_bypass` lets through gets `true`.
`user.custom_permission?(key)` and `PermissionForge.custom_permission?(user, key)` answer whether the person's
Permission Sets grant the key, and never ask the bypass. Use the helper for what a page shows next to a guarded
action, and the model check where only a real grant counts (an export the bypass must not reach, a report of who holds
what).

`PermissionForge::CustomPermissions::Guard.call(key:, user:, controller:)` answers the full decision, a
`Guard::Decision`: `allowed?` / `denied?`, `reason` (`:granted`, `:guard_bypassed`, `:nil_user_denied` or
`:custom_permission_denied`), `key` (the key asked) and `bypass_reason` (`'guard_bypass'` when the bypass let it
through, else `nil`).

## In the admin

- **A set's Custom permissions tab** lists every declared key, by category, as a switch: on grants the key to the
  set's holders (in a Muting Permission Set, takes it away). The switches save with the editor's "Review and save",
  which lists each change first. Switching a key on adds a row when the set has none; switching it off sets the row's
  `is_active` to false (a declared key's row is never deleted). Rows of keys nobody declares are listed apart, never
  switched; tick Remove on one and Review and save deletes it (its `permission_set_custom_permission.destroyed`
  event is written). A locked set shows the switches and the Remove boxes disabled.
  `config.admin_change_authorization` is asked `:update` of the set, then `:toggle` of each row switched, `:create` of
  a frozen copy of each row added and `:destroy` of each row removed, as stored
  ([admin_change_authorization](configuration.md#admin_change_authorization)).
- **Switching a set between granting and muting** flips what its rows mean: a key it granted is taken away instead,
  or the other way round. The confirmation page lists those keys (the active rows of declared keys) before you
  confirm.
- **Home** lists every row whose key nobody declares any more (the card "Custom permissions nobody declares", the
  same rows as the security audit's `undeclared_custom_permissions`), says whether the row would grant again once the
  key is declared, and links to its set's Custom permissions tab. Remove such rows before you declare the key again:
  one by one in the tab, or all of them with the rake task below.
- **`bin/rails permission_forge:custom_permissions:purge_orphans`** removes every row whose key nobody declares. It is
  a dry run by default: it lists each row (key, set, on or off) and the count and changes nothing. With
  `DRY_RUN=false` (or `0`, `no`) it deletes them through the model, so each row writes its
  `permission_set_custom_permission.destroyed` event and its holders' cached permissions are invalidated, then one
  `cleanup.orphan_custom_permissions` event names the keys, the sets and the count. A row whose key is declared
  again before it is reached is left alone, and a second run finds nothing. `ACTOR=` and `REASON=` say who ran it and
  why. With a tenant current it removes that tenant's rows; with none, every tenant's
  ([multi-tenancy](multi-tenancy.md)). **With nothing declared at all** (every row would go, which more often means
  the declarations did not load than that every key was retired) a real run removes nothing, prints `Refused:` and
  exits with status 1; add `FORCE=true` if every key was really retired. A dry run still lists the rows.
  `PermissionForge::Services::OrphanCustomPermissionPurger.call(dry_run: false)` does the same from code (it raises
  `PermissionForge::ConfigurationError` where the task refuses; pass `force: true` to remove anyway).
- **A person's Effective access** lists each key they hold or a set blocks, with the sets that grant and block it
  (`Admin::EffectiveAccess#custom_permissions`).
- **A set's Audit trail** filters on custom permissions (the type "Custom permission", in the CSV too).
- A key is shown by its label (the translation or the declared `label:`) followed by the key; a key without a label,
  or one nobody declares any more, by the key alone.

While the table is missing (the upgrade not run yet) these screens show no custom permission and never fail.

## Labels and translations

`label` and `description` answer your application's translation first, in the current locale (`I18n.locale`, or
`label(locale: :sq)`), then the text given to `config.custom_permission`. The translation keys are
`permission_forge.custom_permissions.<key>.label` and `.description`, each dot of the key a level of the locale file:

```yaml file=config/locales/custom_permissions.en.yml
en:
  permission_forge:
    custom_permissions:
      reports:
        sales_dashboard:
          view:
            label: Open the sales dashboard
```

```ruby run
entry = PermissionForge.custom_permissions.fetch('reports.sales_dashboard.view')
entry.label # => "Open the sales dashboard"
entry.declared_label # => "View sales dashboard"
entry.description # => "Open the sales dashboard and its charts."
PermissionForge.custom_permissions.fetch('exports.customers_csv.run').label # => "exports.customers_csv.run"
```

A blank translation counts as none. The label of a permission with neither a translation nor a declared label is its
key. A missing translation never raises, whatever your application's missing-translation setting (the lookup gives
I18n a default). Only a String counts as a translation: a Symbol (an I18n link) or a Proc stored at the key is not
followed, and a text that uses a key I18n reserves (`%{scope}`, `%{default}`) is refused by I18n; each counts as no
translation, so the declared text is shown. A locale I18n does not have raises `I18n::InvalidLocale`, as `I18n.t`
does.

## The unknown-key option

`config.unknown_custom_permission_strategy` decides what a check of a key nobody declared does: `:raise` (the
default) raises `PermissionForge::UnknownCustomPermissionError`, so a typo fails loudly in development and tests;
`:deny` answers `false` and logs the warning `unknown_custom_permission`, for an application that removes declarations
while old code may still ask. Neither grants. See the
[option reference](configuration.md#unknown_custom_permission_strategy).

## In tests

Declarations are code, not settings: they are kept outside `PermissionForge.configuration`, so
`PermissionForge.reset!` (which puts every setting back to its default) keeps the ones your initializers made. A test
that declares a key of its own forgets it afterwards with `PermissionForge.reset_custom_permissions!`, which forgets
every declaration, your initializers' too; declare those again (for example from a helper your initializer and your
test both call) if later tests need them.

```ruby fragment
teardown do
  PermissionForge.reset_custom_permissions!
  MyApp::CustomPermissions.declare_all # the method your initializer calls
end
```
