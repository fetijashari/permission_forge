# Custom Permissions

> **Status: declaration API.** This release lets you declare custom permissions and read what you declared. No
> Permission Set can grant one yet, and nothing checks one: declaring a key changes no access. Grants, checks and
> the admin screens for them arrive in a later release.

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
letters, digits or underscores. A key is at most 100 characters.

| Key | |
|---|---|
| `reports.sales_dashboard.view` | accepted |
| `billing_v2.invoice.export` | accepted |
| `reports` | refused: one segment (the namespace is required) |
| `Reports.view` | refused: upper case |
| `reports.sales dashboard` | refused: a space |
| `reports..view`, `reports.`, `.reports` | refused: an empty segment |
| `reports.2fa` | refused: a segment starts with a digit |

A malformed key, or a key declared twice, raises `PermissionForge::ConfigurationError` when the initializer runs, so
the application does not boot with it.

### Declaring from an engine

Declarations accumulate, in the order they run, across every `PermissionForge.configure` block: an engine or plugin
declares its own in its initializer, and the application declares the rest. Two declarations of the same key raise,
whoever made them, so give an engine's keys their own first segment (`my_engine.reports.view`).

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

A declaration builds a new registry; nothing changes one in place. A registry read before a declaration keeps the
entries it had.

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
key. A missing translation never raises, whatever your application's missing-translation setting.

## The unknown-key option

`config.unknown_custom_permission_strategy` (`:raise`, the default, or `:deny`) is accepted and validated now, but
**nothing reads it in this release**: it is there so an initializer written for the release that adds the checks
already holds a valid value. See the [option reference](configuration.md#unknown_custom_permission_strategy).

## In tests

The declarations are part of `PermissionForge.configuration`. `PermissionForge.reset!`, which replaces the whole
configuration with the defaults, forgets them with every other setting.
